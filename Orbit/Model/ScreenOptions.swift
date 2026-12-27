import Foundation
import rootshellVNC

enum DesktopSizing: String, CaseIterable {
    case fit, fill

    // Older versions saved the last session's crop under "fillDesktop".
    static let startKey = "startingDesktopSizing"
    var label: String { self == .fit ? "Fit entire screen" : "Fill screen" }
}

enum ScreenQuality: String, Codable, CaseIterable {
    case inherited, standard, full, high

    var label: String {
        switch self {
        case .inherited: "App default"
        case .standard: "Standard"
        case .full: "Full quality"
        case .high: "High performance"
        }
    }
}

enum ScreenLayout: String, Codable, CaseIterable {
    case single, combined, match, hd, wide, dual

    var label: String {
        switch self {
        case .single: "One display"
        case .combined: "All displays"
        case .match: "Fit this device"
        case .hd: "1280 × 800"
        case .wide: "1920 × 1080"
        case .dual: "Two virtual displays"
        }
    }

    var fixedSize: CGSize? {
        switch self {
        case .hd: CGSize(width: 1280, height: 800)
        case .wide: CGSize(width: 1920, height: 1080)
        default: nil
        }
    }
}

struct ScreenOptions: Codable, Hashable {
    // Migrate legacy profiles without changing the requested display layout.
    private var directMacLogin: Bool?
    var tunnel: Bool {
        get { directMacLogin != true }
        set { directMacLogin = newValue ? nil : true }
    }
    var quality = ScreenQuality.inherited
    var layout = ScreenLayout.single
    var separateSession = false
    var observe = false
    var audio: Bool?
    var lockOnExit = false
    var pointerSpeed = 1.0
    var controls: RemoteControls?
    var input: RemoteControls {
        get { controls ?? RemoteControls() }
        set { controls = newValue == RemoteControls() ? nil : newValue }
    }

    func resolvedQuality(defaults: UserDefaults = .standard) -> ScreenQuality {
        let fallback = ScreenQuality(rawValue: defaults.string(forKey: "quality") ?? "") ?? .standard
        let choice = quality == .inherited ? fallback : quality
        return (choice == .high && tunnel) || choice == .inherited ? .standard : choice
    }

    func configuration(for mac: Mac, defaults: UserDefaults = .standard) -> VNCConfiguration {
        let mode = resolvedQuality(defaults: defaults)
        let native = mac.screenLogin != .vnc
        let layout = !native || (self.layout == .dual && mode != .high) ? ScreenLayout.single : self.layout
        let multiple = layout == .combined || layout == .dual
        let virtual = layout != .single && layout != .combined
        var config = VNCConfiguration(
            videoQualityMode: mode == .high ? .adaptive : (mode == .full ? .fullQuality : .standard),
            displaySizingMode: virtual ? .matchClient : .remoteDisplay,
            displayMode: multiple ? (virtual ? .twoVirtualDisplays : .allDisplaysCombined) : .oneDisplay,
            enableRemoteAudio: mode == .high && (audio ?? defaults.bool(forKey: "audio")),
            reconnectionPolicy: .init(isEnabled: false, maximumAttempts: 0)
        )
        config.fixedVirtualDisplayPointSize = layout.fixedSize
        config.sessionPreference = native && separateSession ? .separateSession : .shareConsole
        if native && layout == .single && mode != .high {
            config.preferredDisplayID = (defaults.object(forKey: mac.displayIDKey) as? NSNumber)?.uint32Value
        }
        switch mac.screenLogin {
        case .mac: config.securityPolicy = .macAuthentication
        case .legacy: config.securityPolicy = .apple30
        case .vnc: config.securityPolicy = .vncAuthentication
        }
        return config
    }
}
