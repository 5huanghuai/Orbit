import AppIntents
import CoreSpotlight
import Foundation
import UniformTypeIdentifiers
import Observation

enum OpenMode: String, Codable, AppEnum, CaseIterable {
    case screen, observe, ssh, tern, files

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Connection"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .screen: "Screen", .observe: "Observe", .ssh: "SSH", .tern: "Tern", .files: "Files"
    ]
    var label: String {
        switch self {
        case .screen: "Screen"
        case .observe: "Observe"
        case .ssh: "SSH"
        case .tern: "Tern"
        case .files: "Files"
        }
    }
}

struct QuickConnect: Identifiable, Equatable, Codable, Hashable {
    let mode: OpenMode
    let computer: UUID?
    var id: String { "\(mode.rawValue)/\(computer?.uuidString ?? "favorite")" }
    var url: URL { URL(string: "orbit://" + id)! }

    init(_ mode: OpenMode, computer: UUID?) {
        self.mode = mode
        self.computer = computer
    }

    /// Links identify existing profiles only.
    init?(url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == "orbit", let action = parts.host, let mode = OpenMode(rawValue: action),
              parts.port == nil, parts.user == nil, parts.password == nil, parts.query == nil,
              parts.fragment == nil, parts.path.hasPrefix("/") else { return nil }
        let value = String(parts.path.dropFirst())
        guard value == "favorite" || UUID(uuidString: value) != nil else { return nil }
        self.init(mode, computer: UUID(uuidString: value))
    }

    func resolve(in macs: [Mac]) -> Launch? {
        let target = computer.map { id in macs.first { $0.id == id } } ?? macs.first { $0.pinned == true }
        guard let target else { return nil }
        let service: Service = switch mode {
        case .screen, .observe: .desktop
        case .ssh: .terminal
        case .tern: .tern
        case .files: .files
        }
        return Launch(mac: target, service: service, observe: mode == .observe ? true : nil)
    }
}

@Observable @MainActor final class ShortcutInbox {
    static let shared = ShortcutInbox()
    var pending: QuickConnect?
}

struct SavedComputer: AppEntity {
    let id: UUID
    let name: String
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Saved Mac"
    static var defaultQuery = ComputerQuery()
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: "desktopcomputer"))
    }
}

struct ComputerQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [SavedComputer] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }
    func entities(matching string: String) async throws -> [SavedComputer] {
        try await suggestedEntities().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }
    @MainActor func suggestedEntities() async throws -> [SavedComputer] {
        Library().macs.map { SavedComputer(id: $0.id, name: $0.name) }
    }
}

struct ConnectToMacIntent: AppIntent {
    static var title: LocalizedStringResource = "Connect to Mac"
    static var openAppWhenRun: Bool { true }
    @available(iOS 26.0, *) static var supportedModes: IntentModes { .foreground(.immediate) }
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }

    @Parameter(title: "Mac") var computer: SavedComputer
    @Parameter(title: "Connection", default: .screen) var mode: OpenMode

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$mode) on \(\.$computer)")
    }

    @MainActor func perform() async throws -> some IntentResult {
        ShortcutInbox.shared.pending = QuickConnect(mode, computer: computer.id)
        return .result()
    }
}

struct OrbitShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ConnectToMacIntent(), phrases: [
            "Connect to \(\.$computer) in \(.applicationName)",
            "Connect to my Mac with \(.applicationName)"
        ], shortTitle: "Connect to Mac", systemImageName: "display")
    }
}

@MainActor enum ComputerSearch {
    static let domain = "app.orbit.computers"
    private static var update: Task<Void, Never>?

    static func refresh(_ macs: [Mac], enabled: Bool) {
        let previous = update
        previous?.cancel()
        update = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            let index = CSSearchableIndex.default()
            do {
                try await index.deleteSearchableItems(withDomainIdentifiers: [domain])
                guard enabled, !macs.isEmpty, !Task.isCancelled else { return }
                let items = macs.map { mac in
                    let attributes = CSSearchableItemAttributeSet(contentType: .item)
                    attributes.title = mac.name
                    attributes.contentDescription = "Open Screen Sharing in Orbit"
                    attributes.keywords = ["Orbit", "Mac", "Screen Sharing"]
                    return CSSearchableItem(uniqueIdentifier: mac.id.uuidString, domainIdentifier: domain, attributeSet: attributes)
                }
                try await index.indexSearchableItems(items)
            } catch {
                // Retry on the next launch if Spotlight is temporarily unavailable.
                UserDefaults.standard.set(true, forKey: "retrySearchIndex")
            }
        }
    }
}
