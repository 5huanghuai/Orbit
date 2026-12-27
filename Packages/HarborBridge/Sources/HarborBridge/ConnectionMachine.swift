import Foundation

/// What a workspace's connection is doing, as the interface shows it.
public enum ConnectionStatus: Equatable, Sendable {
    case idle, connecting, connected, reconnecting(Int), detached, offline, blocked, missing
    public var title: String {
        switch self {
        case .idle: return "Ready to connect"
        case .connecting: return "Connecting"
        case .connected: return "Connected"
        case .reconnecting(let attempt): return "Reconnecting · \(attempt)"
        case .detached: return "Disconnected"
        case .offline: return "Waiting for network"
        case .blocked: return "Action needed"
        case .missing: return "Workspace ended"
        }
    }
    public var isLive: Bool { self == .connected }
}

/// Return connection effects without touching the network, timers or UIKit.
public struct ConnectionMachine: Equatable, Sendable {
    public enum Transport: Equatable, Sendable {
        case none
        case connecting(attempt: Int)
        case live
        case retryPending(attempt: Int)
    }

    /// Why the connection is not wanted any more. Each needs the user before trying again.
    public enum Stop: Equatable, Sendable {
        /// Disconnect was chosen.
        case user
        /// tmux detached while SSH stayed up: another device took over, or someone detached.
        case detached
        /// The workspace's session no longer exists on the host.
        case sessionMissing
        /// The user ended the workspace.
        case ended
        /// The host signs in with a password and none is held.
        case password
        /// The host refused the key or password.
        case credentials
        /// The host key is unknown or has changed.
        case trust
        case missingTmux
        /// A local key or Keychain problem.
        case vault
        /// tmux could not create the workspace's session; the host's own reason.
        case provisionFailed(String)
    }

    public enum Failure: Equatable, Sendable {
        /// The connection dropped or could not be made; worth retrying.
        case transient
        case detached, sessionMissing, credentials, trust, missingTmux, vault, passwordRequired
        case provisionFailed(String)
    }

    public enum Event: Equatable, Sendable {
        /// The workspace is on screen: connect unless something has said not to.
        case open
        /// The user asked to try again. Clears any stop.
        case reconnect
        case passwordProvided
        /// The user chose to disconnect, keeping the workspace running on the host.
        case disconnect
        /// The user ended the workspace on the host.
        case ended
        /// The app is in front and unlocked, or not.
        case foreground(Bool)
        case network(Bool)
        case connected(generation: Int)
        case failed(generation: Int, Failure)
        case retryDue(generation: Int)
        /// The background grace period ran out, or iOS ended the background time early.
        case graceExpired(generation: Int)
    }

    public enum Effect: Equatable, Sendable {
        /// Close the transport and cancel everything attached to it.
        case teardown
        /// Start one connection attempt under this generation.
        case connect(generation: Int, attempt: Int)
        /// Report `.retryDue(generation:)` after the backoff for this attempt.
        case scheduleRetry(generation: Int, attempt: Int)
        /// Report graceExpired when the background hold expires.
        case holdInBackground(generation: Int)
        case releaseBackgroundHold
        case forgetPassword
        case askForPassword
    }

    /// The user is trying to use this workspace.
    public private(set) var wanted = false
    public private(set) var foreground: Bool
    public private(set) var network: Bool
    public private(set) var transport: Transport = .none
    /// A connection is being kept alive while the app is in the background.
    public private(set) var holding = false
    public private(set) var generation = 0
    public private(set) var stop: Stop?
    public private(set) var passwordHeld = false
    public let passwordNeeded: Bool
    /// The workspace has been opened at least once. Tells "never asked" from "paused".
    public private(set) var opened = false

    public init(passwordNeeded: Bool, foreground: Bool = true, network: Bool = true) {
        self.passwordNeeded = passwordNeeded
        self.foreground = foreground
        self.network = network
    }

    public var status: ConnectionStatus {
        switch transport {
        case .live: return .connected
        case .connecting(let attempt): return attempt == 0 ? .connecting : .reconnecting(attempt)
        case .retryPending(let attempt): return .reconnecting(attempt)
        case .none: break
        }
        if let stop {
            switch stop {
            case .sessionMissing, .ended: return .missing
            case .user, .detached: return .detached
            case .password, .credentials, .trust, .missingTmux, .vault, .provisionFailed: return .blocked
            }
        }
        guard opened, wanted else { return .idle }
        if !network { return .offline }
        if !foreground { return .detached }
        return .idle
    }

    /// Wanted, but set aside because the app left the foreground.
    public var isPaused: Bool { opened && wanted && !foreground && transport == .none && stop == nil }

    public mutating func handle(_ event: Event) -> [Effect] {
        switch event {
        case .open:
            opened = true
            // A deliberate stop must cancel pending retries.
            guard stop == nil else { return [] }
            wanted = true
            if passwordNeeded && !passwordHeld { return block(.password, askForPassword: true) }
            return transport == .none ? start(attempt: 0) : []

        case .reconnect:
            opened = true
            stop = nil
            wanted = true
            if passwordNeeded && !passwordHeld { return block(.password, askForPassword: true) }
            return start(attempt: 0)

        case .passwordProvided:
            passwordHeld = true
            return handle(.reconnect)

        case .disconnect:
            return stopWanting(.user, forgetPassword: true)

        case .ended:
            return stopWanting(.ended, forgetPassword: true)

        case .foreground(let active):
            guard active != foreground else { return [] }
            foreground = active
            return active ? enteredForeground() : leftForeground()

        case .network(let available):
            guard available != network else { return [] }
            network = available
            if !available {
                guard transport != .none else { return [] }
                var effects = tearDown()
                // Nothing is held any more; in the background that is a real departure.
                if !foreground { effects += forgetPassword() }
                return effects
            }
            return wanted && foreground && stop == nil && transport == .none ? start(attempt: 0) : []

        case .connected(let reported):
            guard reported == generation, case .connecting = transport else { return [] }
            transport = .live
            return []

        case .failed(let reported, let failure):
            guard reported == generation, transport != .none else { return [] }
            return failed(failure)

        case .retryDue(let reported):
            guard reported == generation, case .retryPending(let attempt) = transport else { return [] }
            return start(attempt: attempt)

        case .graceExpired(let reported):
            guard reported == generation, holding, !foreground else { return [] }
            return tearDown() + forgetPassword()
        }
    }

    // MARK: - Transitions

    private mutating func enteredForeground() -> [Effect] {
        var effects: [Effect] = []
        if holding { holding = false; effects.append(.releaseBackgroundHold) }
        // Keep the existing transport if it survived in the background.
        guard transport == .none, wanted, stop == nil, network else { return effects }
        return effects + start(attempt: 0)
    }

    private mutating func leftForeground() -> [Effect] {
        switch transport {
        case .live, .connecting:
            guard wanted else { return [] }
            holding = true
            return [.holdInBackground(generation: generation)]
        case .retryPending:
            // There is no live transport to close.
            return tearDown() + forgetPassword()
        case .none:
            // An inactive scene before the first login is not a disconnect.
            return forgetPassword()
        }
    }

    private mutating func failed(_ failure: Failure) -> [Effect] {
        switch failure {
        case .transient:
            let next: Int
            if case .connecting(let attempt) = transport { next = attempt + 1 } else { next = 1 }
            var effects = tearDown()
            guard wanted, foreground, network else {
                if !foreground { effects += forgetPassword() }
                return effects
            }
            transport = .retryPending(attempt: next)
            effects.append(.scheduleRetry(generation: generation, attempt: next))
            return effects
        case .detached: return stopWanting(.detached, forgetPassword: false)
        case .sessionMissing: return stopWanting(.sessionMissing, forgetPassword: false)
        // A refused password must not be retried with the same wrong password.
        case .credentials: return stopWanting(.credentials, forgetPassword: true)
        case .trust: return stopWanting(.trust, forgetPassword: false)
        case .missingTmux: return stopWanting(.missingTmux, forgetPassword: false)
        case .vault: return stopWanting(.vault, forgetPassword: false)
        case .passwordRequired: return stopWanting(.password, forgetPassword: true)
        case .provisionFailed(let reason): return stopWanting(.provisionFailed(reason), forgetPassword: false)
        }
    }

    /// Starts an attempt if the environment allows, otherwise waits for it to.
    private mutating func start(attempt: Int) -> [Effect] {
        guard wanted, stop == nil else { return [] }
        if passwordNeeded && !passwordHeld { return block(.password, askForPassword: false) }
        var effects = tearDown()
        guard foreground, network else { return effects }
        transport = .connecting(attempt: attempt)
        effects.append(.connect(generation: generation, attempt: attempt))
        return effects
    }

    /// Invalidate callbacks from the previous generation.
    private mutating func tearDown() -> [Effect] {
        generation += 1
        var effects: [Effect] = []
        if transport != .none { transport = .none; effects.append(.teardown) }
        if holding { holding = false; effects.append(.releaseBackgroundHold) }
        return effects
    }

    private mutating func stopWanting(_ reason: Stop, forgetPassword forget: Bool) -> [Effect] {
        var effects = tearDown()
        wanted = false
        stop = reason
        if forget { effects += forgetPassword() }
        return effects
    }

    private mutating func block(_ reason: Stop, askForPassword ask: Bool) -> [Effect] {
        var effects = stopWanting(reason, forgetPassword: false)
        if ask { effects.append(.askForPassword) }
        return effects
    }

    private mutating func forgetPassword() -> [Effect] {
        guard passwordHeld else { return [] }
        passwordHeld = false
        return [.forgetPassword]
    }
}
