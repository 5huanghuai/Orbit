import XCTest
@testable import HarborBridge

/// Exercise connection transitions independently of the network.
final class ConnectionMachineTests: XCTestCase {
    private func machine(password: Bool = false) -> ConnectionMachine {
        ConnectionMachine(passwordNeeded: password)
    }
    private func connect(_ m: ConnectionMachine, attempt: Int = 0) -> ConnectionMachine.Effect {
        .connect(generation: m.generation, attempt: attempt)
    }

    // MARK: - The bug that motivated this

    /// Unlock may complete before the scene becomes active.
    func testRestoredWorkspaceConnectsWhenUnlockLandsBeforeTheSceneIsActive() {
        var m = machine()
        XCTAssertEqual(m.handle(.foreground(false)), [], "backgrounding with nothing open is not a departure")
        XCTAssertEqual(m.handle(.open), [], "no connecting from the background")
        let effects = m.handle(.foreground(true))
        XCTAssertEqual(effects, [connect(m)])
        XCTAssertEqual(m.status, .connecting)
    }

    /// The same race in the other order must also end connected.
    func testOpeningThenLosingAndRegainingForegroundKeepsTheAttempt() {
        var m = machine()
        XCTAssertEqual(m.handle(.open), [connect(m)])
        let hold = m.handle(.foreground(false))
        XCTAssertEqual(hold, [.holdInBackground(generation: m.generation)], "an attempt in flight is held, not abandoned")
        XCTAssertEqual(m.handle(.foreground(true)), [.releaseBackgroundHold], "and survives a quick return untouched")
        XCTAssertEqual(m.status, .connecting)
        XCTAssertEqual(m.handle(.connected(generation: m.generation)), [])
        XCTAssertEqual(m.status, .connected)
    }

    // MARK: - Opening

    func testOpeningAKeyHostConnectsOnce() {
        var m = machine()
        XCTAssertEqual(m.status, .idle)
        XCTAssertEqual(m.handle(.open), [connect(m)])
        XCTAssertEqual(m.handle(.open), [], "opening again while connecting must not start a second attempt")
        _ = m.handle(.connected(generation: m.generation))
        XCTAssertEqual(m.handle(.open), [], "nor while live")
    }

    func testOpeningAPasswordHostAsksAndDoesNotConnect() {
        var m = machine(password: true)
        XCTAssertEqual(m.handle(.open), [.askForPassword])
        XCTAssertEqual(m.status, .blocked)
        XCTAssertEqual(m.stop, .password)
    }

    func testProvidingThePasswordConnects() {
        var m = machine(password: true)
        _ = m.handle(.open)
        XCTAssertEqual(m.handle(.passwordProvided), [connect(m)])
        XCTAssertEqual(m.status, .connecting)
        XCTAssertNil(m.stop)
    }

    func testCancellingThePasswordThenReconnectingAsksAgain() {
        var m = machine(password: true)
        _ = m.handle(.open)
        XCTAssertEqual(m.handle(.reconnect), [.askForPassword])
        XCTAssertEqual(m.status, .blocked)
    }

    // MARK: - Background

    func testABriefTripToAnotherAppKeepsTheConnection() {
        var m = machine()
        _ = m.handle(.open); _ = m.handle(.connected(generation: m.generation))
        let generation = m.generation
        XCTAssertEqual(m.handle(.foreground(false)), [.holdInBackground(generation: generation)])
        XCTAssertEqual(m.status, .connected, "still connected while held")
        XCTAssertEqual(m.handle(.foreground(true)), [.releaseBackgroundHold])
        XCTAssertEqual(m.status, .connected)
        XCTAssertEqual(m.generation, generation, "nothing was restarted")
    }

    func testStayingAwayPastTheGracePeriodTearsDownThenReconnectsOnReturn() {
        var m = machine(password: true)
        _ = m.handle(.open); _ = m.handle(.passwordProvided)
        _ = m.handle(.connected(generation: m.generation))
        _ = m.handle(.foreground(false))
        let expired = m.handle(.graceExpired(generation: m.generation))
        XCTAssertEqual(expired, [.teardown, .releaseBackgroundHold, .forgetPassword])
        XCTAssertEqual(m.status, .detached)
        XCTAssertTrue(m.isPaused)
        // A password host must be asked again rather than connect with a dropped password.
        XCTAssertEqual(m.handle(.foreground(true)), [])
        XCTAssertEqual(m.status, .blocked)
        XCTAssertEqual(m.stop, .password)
    }

    func testAKeyHostReconnectsByItselfAfterTheGracePeriod() {
        var m = machine()
        _ = m.handle(.open); _ = m.handle(.connected(generation: m.generation))
        _ = m.handle(.foreground(false))
        _ = m.handle(.graceExpired(generation: m.generation))
        XCTAssertEqual(m.handle(.foreground(true)), [connect(m)])
        XCTAssertEqual(m.status, .connecting)
    }

    func testAGraceExpiryAfterReturningIsIgnored() {
        var m = machine()
        _ = m.handle(.open); _ = m.handle(.connected(generation: m.generation))
        _ = m.handle(.foreground(false))
        let generation = m.generation
        _ = m.handle(.foreground(true))
        XCTAssertEqual(m.handle(.graceExpired(generation: generation)), [])
        XCTAssertEqual(m.status, .connected)
    }

    func testLeavingDuringARetryDoesNotRetryInTheBackground() {
        var m = machine()
        _ = m.handle(.open)
        _ = m.handle(.failed(generation: m.generation, .transient))
        let retryGeneration = m.generation
        XCTAssertEqual(m.handle(.foreground(false)), [.teardown])
        XCTAssertEqual(m.handle(.retryDue(generation: retryGeneration)), [], "the pending retry is void")
        XCTAssertEqual(m.handle(.foreground(true)), [connect(m)])
    }

    // MARK: - Failure and retry

    func testATransientFailureRetriesWithBackoffAndCountsAttempts() {
        var m = machine()
        _ = m.handle(.open)
        let failed = m.handle(.failed(generation: m.generation, .transient))
        XCTAssertEqual(failed, [.teardown, .scheduleRetry(generation: m.generation, attempt: 1)])
        XCTAssertEqual(m.status, .reconnecting(1))
        XCTAssertEqual(m.handle(.retryDue(generation: m.generation)), [.teardown, connect(m, attempt: 1)])
        XCTAssertEqual(m.status, .reconnecting(1))
        _ = m.handle(.failed(generation: m.generation, .transient))
        XCTAssertEqual(m.status, .reconnecting(2))
    }

    /// A live connection that drops is attempt 1, not a continuation of an old count.
    func testDroppingALiveConnectionStartsCountingAgain() {
        var m = machine()
        _ = m.handle(.open)
        _ = m.handle(.failed(generation: m.generation, .transient))
        _ = m.handle(.retryDue(generation: m.generation))
        _ = m.handle(.connected(generation: m.generation))
        _ = m.handle(.failed(generation: m.generation, .transient))
        XCTAssertEqual(m.status, .reconnecting(1))
    }

    /// Callbacks from an attempt that has been superseded must not touch the current one.
    func testReportsFromASupersededAttemptAreIgnored() {
        var m = machine()
        _ = m.handle(.open)
        let old = m.generation
        _ = m.handle(.reconnect)
        XCTAssertEqual(m.handle(.failed(generation: old, .credentials)), [])
        XCTAssertEqual(m.handle(.connected(generation: old)), [])
        XCTAssertEqual(m.status, .connecting)
        XCTAssertNil(m.stop)
    }

    func testFailuresThatRetryingCannotFixStopAndSaySo() {
        let cases: [(ConnectionMachine.Failure, ConnectionMachine.Stop, ConnectionStatus)] = [
            (.trust, .trust, .blocked),
            (.credentials, .credentials, .blocked),
            (.missingTmux, .missingTmux, .blocked),
            (.vault, .vault, .blocked),
            (.provisionFailed("File name too long"), .provisionFailed("File name too long"), .blocked),
            (.sessionMissing, .sessionMissing, .missing),
            (.detached, .detached, .detached),
        ]
        for (failure, stop, status) in cases {
            var m = machine()
            _ = m.handle(.open)
            let effects = m.handle(.failed(generation: m.generation, failure))
            XCTAssertEqual(effects, [.teardown], "\(failure) must not schedule a retry")
            XCTAssertEqual(m.stop, stop)
            XCTAssertEqual(m.status, status, "\(failure)")
            XCTAssertEqual(m.handle(.open), [], "\(failure): reopening waits for an explicit reconnect")
            XCTAssertEqual(m.handle(.foreground(false)), [])
            XCTAssertEqual(m.handle(.foreground(true)), [], "\(failure): returning does not retry either")
            XCTAssertEqual(m.handle(.reconnect), [connect(m)], "\(failure): Reconnect tries again")
        }
    }

    /// A refused password must not be retried with the same wrong password.
    func testARefusedPasswordIsForgotten() {
        var m = machine(password: true)
        _ = m.handle(.open); _ = m.handle(.passwordProvided)
        XCTAssertEqual(m.handle(.failed(generation: m.generation, .credentials)), [.teardown, .forgetPassword])
        XCTAssertEqual(m.handle(.reconnect), [.askForPassword])
    }

    // MARK: - Network

    func testLosingTheNetworkPausesAndRegainingItReconnects() {
        var m = machine()
        _ = m.handle(.open); _ = m.handle(.connected(generation: m.generation))
        XCTAssertEqual(m.handle(.network(false)), [.teardown])
        XCTAssertEqual(m.status, .offline)
        XCTAssertEqual(m.handle(.network(true)), [connect(m)])
    }

    func testTheNetworkReturningWhileInTheBackgroundWaitsForTheForeground() {
        var m = machine()
        _ = m.handle(.open); _ = m.handle(.connected(generation: m.generation))
        _ = m.handle(.foreground(false))
        XCTAssertEqual(m.handle(.network(false)), [.teardown, .releaseBackgroundHold])
        XCTAssertEqual(m.handle(.network(true)), [])
        XCTAssertEqual(m.handle(.foreground(true)), [connect(m)])
    }

    func testOpeningWhileOfflineWaitsForTheNetwork() {
        var m = machine()
        _ = m.handle(.network(false))
        XCTAssertEqual(m.handle(.open), [])
        XCTAssertEqual(m.status, .offline)
        XCTAssertEqual(m.handle(.network(true)), [connect(m)])
    }

    // MARK: - Leaving on purpose

    func testDisconnectStopsAndStaysStoppedUntilReconnect() {
        var m = machine(password: true)
        _ = m.handle(.open); _ = m.handle(.passwordProvided)
        _ = m.handle(.connected(generation: m.generation))
        XCTAssertEqual(m.handle(.disconnect), [.teardown, .forgetPassword])
        XCTAssertEqual(m.status, .detached)
        XCTAssertEqual(m.handle(.open), [])
        XCTAssertEqual(m.handle(.foreground(false)), [])
        XCTAssertEqual(m.handle(.foreground(true)), [])
        XCTAssertEqual(m.handle(.reconnect), [.askForPassword])
    }

    func testEndingTheWorkspaceReportsItMissing() {
        var m = machine()
        _ = m.handle(.open); _ = m.handle(.connected(generation: m.generation))
        XCTAssertEqual(m.handle(.ended), [.teardown])
        XCTAssertEqual(m.status, .missing)
        XCTAssertEqual(m.stop, .ended)
    }

    // MARK: - Invariants under arbitrary sequences

    func testInvariantsHoldUnderRandomEventSequences() {
        var rng = SeededGenerator(seed: 0x4841_5242)
        for run in 0..<3000 {
            var m = machine(password: run % 3 == 0)
            var lastGeneration = m.generation
            for step in 0..<40 {
                let event = randomEvent(for: m, using: &rng)
                let effects = m.handle(event)
                let context = "run \(run) step \(step) after \(event)"

                XCTAssertGreaterThanOrEqual(m.generation, lastGeneration, "generation went backwards: \(context)")
                lastGeneration = m.generation
                for effect in effects {
                    if case .connect(let generation, _) = effect {
                        XCTAssertTrue(m.foreground && m.network, "connected from background or offline: \(context)")
                        XCTAssertEqual(generation, m.generation, "connect for a stale generation: \(context)")
                        XCTAssertTrue(!m.passwordNeeded || m.passwordHeld, "connected without a password: \(context)")
                    }
                }
                XCTAssertLessThanOrEqual(effects.filter { if case .connect = $0 { return true }; return false }.count, 1,
                                         "two attempts from one event: \(context)")
                if m.transport != .none { XCTAssertTrue(m.wanted, "a transport nobody wants: \(context)") }
                if m.holding {
                    XCTAssertFalse(m.foreground, "holding while in the foreground: \(context)")
                    XCTAssertTrue(m.transport == .live || { if case .connecting = m.transport { return true }; return false }(),
                                  "holding nothing: \(context)")
                }
                XCTAssertEqual(m.status == .connected, m.transport == .live, "status disagrees with transport: \(context)")
                if m.stop != nil { XCTAssertFalse(m.wanted, "stopped yet wanted: \(context)") }
            }
            // Liveness: from any state, coming back with a network and asking again connects.
            _ = m.handle(.network(true))
            _ = m.handle(.foreground(true))
            if m.passwordNeeded { _ = m.handle(.passwordProvided) } else { _ = m.handle(.reconnect) }
            XCTAssertTrue([.connecting, .connected].contains(m.status) || { if case .reconnecting = m.status { return true }; return false }(),
                          "run \(run): could not get back to connecting, ended \(m.status)")
        }
    }

    private func randomEvent(for m: ConnectionMachine, using rng: inout SeededGenerator) -> ConnectionMachine.Event {
        // Mostly current generations, sometimes stale ones, because late callbacks are real.
        let generation = Int.random(in: 0...3, using: &rng) == 0
            ? max(0, m.generation - Int.random(in: 1...3, using: &rng)) : m.generation
        let failures: [ConnectionMachine.Failure] = [.transient, .transient, .transient, .detached, .sessionMissing,
                                                    .credentials, .trust, .missingTmux, .vault, .passwordRequired,
                                                    .provisionFailed("x")]
        switch Int.random(in: 0..<13, using: &rng) {
        case 0: return .open
        case 1: return .reconnect
        case 2: return .disconnect
        case 3: return .passwordProvided
        case 4, 5: return .foreground(Bool.random(using: &rng))
        case 6: return .network(Bool.random(using: &rng))
        case 7, 8: return .connected(generation: generation)
        case 9: return .failed(generation: generation, failures.randomElement(using: &rng)!)
        case 10: return .retryDue(generation: generation)
        case 11: return .graceExpired(generation: generation)
        default: return .ended
        }
    }
}

/// SplitMix64: small, fast, and the same sequence on every machine.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
