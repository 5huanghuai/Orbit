import Foundation

/// Folders reference saved profiles by ID.
struct DeviceFolder: Identifiable, Hashable, Codable {
    enum Tint: String, CaseIterable, Codable {
        case blue, violet, mint, amber, rose, graphite
    }

    enum Emblem: String, CaseIterable, Codable {
        case folder = "folder.fill"
        case macs = "desktopcomputer"
        case servers = "server.rack"
        case inference = "cpu"
        case development = "chevron.left.forwardslash.chevron.right"
        case home = "house.fill"
    }

    var id = UUID()
    var name = ""
    var tint = Tint.blue
    var emblem = Emblem.folder
    var members = Set<UUID>()

    static let storageKey = "dashboard.folders.v1"
    var countLabel: String {
        members.isEmpty ? "Empty" : members.count == 1 ? "1 device" : "\(members.count) devices"
    }

    func issue(in folders: [Self]) -> String? {
        let clean = name.trim
        if clean.isEmpty { return "Give your folder a name." }
        if clean.count > 60 || clean.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) {
            return "Choose a name of up to 60 characters."
        }
        if folders.contains(where: { $0.id != id && $0.name.localizedCaseInsensitiveCompare(clean) == .orderedSame }) {
            return "A folder with this name already exists."
        }
        return nil
    }

    static func load(from defaults: UserDefaults, devices: [Mac]) -> [Self] {
        guard let data = defaults.data(forKey: storageKey),
              let folders = try? JSONDecoder().decode([Self].self, from: data) else { return [] }
        var available = Set(devices.map(\.id))
        var seen = Set<UUID>()
        return folders.compactMap { record in
            guard seen.insert(record.id).inserted else { return nil }
            var folder = record
            folder.members.formIntersection(available)
            available.subtract(folder.members)
            return folder
        }
    }

    struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
