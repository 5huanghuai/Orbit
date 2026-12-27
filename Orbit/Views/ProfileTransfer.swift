import SwiftUI
import UniformTypeIdentifiers

/// Only export declarative profile settings.
struct ProfileArchive: FileDocument, Codable {
    static var readableContentTypes: [UTType] { [.json] }
    static let byteLimit = 2 * 1024 * 1024
    private let version: Int
    private let computers: [Mac]

    init(_ macs: [Mac]) {
        version = 1
        computers = macs.map { profile in
            var copy = profile
            copy.id = UUID()
            copy.pinned = nil
            copy.screenSlot = nil
            copy.sshSlot = nil
            return copy
        }
    }

    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self = try JSONDecoder().decode(Self.self, from: bytes)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try JSONEncoder().encode(self))
    }

    enum ImportError: LocalizedError {
        case invalid, large, duplicate
        var errorDescription: String? {
            switch self {
            case .invalid: "Choose a valid Orbit profile archive."
            case .large: "This file exceeds the 2 MB import limit."
            case .duplicate: "All these connections are already in your library."
            }
        }
    }

    static func read(_ bytes: Data, existing: [Mac]) throws -> [Mac] {
        guard bytes.count <= byteLimit else { throw ImportError.large }
        guard let archive = try? JSONDecoder().decode(Self.self, from: bytes), archive.version == 1,
              !archive.computers.isEmpty, archive.computers.count <= 500 else { throw ImportError.invalid }
        var additions = [Mac]()
        for record in archive.computers {
            var mac = record.cleaned()
            guard mac.issue == nil, mac.sshPort > 0, mac.screenPort > 0, mac.name.count <= 255,
                  mac.username.count <= 255, (0.5...2).contains(mac.options.pointerSpeed),
                  (0.15...1).contains(mac.options.input.hold),
                  !mac.name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            else { throw ImportError.invalid }
            // Imported profiles never inherit credentials or host identity.
            mac.id = UUID()
            mac.pinned = nil
            mac.screenSlot = nil
            mac.sshSlot = nil
            mac.options.lockOnExit = false
            mac.options.tunnel = true
            mac.useSSHKey = false
            if (existing + additions).contains(where: { other in
                other.local == mac.local && other.tailscale == mac.tailscale && other.username == mac.username &&
                other.screenPort == mac.screenPort && other.sshPort == mac.sshPort
            }) { continue }
            additions.append(mac)
        }
        guard !additions.isEmpty else { throw ImportError.duplicate }
        return additions
    }
}

struct ProfileTransfer: View {
    let library: Library
    @State private var exporting = false
    @State private var importing = false
    @State private var review = [Mac]()
    @State private var selected = Set<UUID>()
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                Button("Export profiles", systemImage: "square.and.arrow.up") { exporting = true }
                    .disabled(library.macs.isEmpty)
                Button("Import profiles", systemImage: "square.and.arrow.down") { importing = true }
            } footer: {
                Text("Move your profiles with Files or iCloud Drive. The JSON file contains addresses, usernames and screen preferences. Keep it private. Passwords, SSH keys and host trust stay on this device.")
            }
            if !review.isEmpty {
                Section {
                    ForEach(review) { mac in
                        Button {
                            if selected.contains(mac.id) { selected.remove(mac.id) }
                            else { selected.insert(mac.id) }
                        } label: {
                            HStack {
                                Image(systemName: selected.contains(mac.id) ? "checkmark.circle.fill" : "circle")
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(mac.name).font(.headline)
                                    if !mac.username.isEmpty { Text(mac.username) }
                                    ForEach(mac.routes()) { route in
                                        Text(mac.address(route)).font(.caption.monospaced())
                                    }
                                    Text("Screen \(String(mac.screenPort)) · SSH \(String(mac.sshPort))").font(.caption)
                                }.foregroundStyle(Color.ink)
                            }
                        }
                    }
                } header: { GroupTitle("Review new connections") } footer: {
                    Text("Select only addresses you trust. Verify host keys again on this device. Imported SSH logins use password mode until you set up a device key.")
                }
                Button("Import selected (\(selected.count))") {
                    do {
                        for mac in review where selected.contains(mac.id) { try library.save(mac) }
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }.disabled(selected.isEmpty)
            }
        }
        .navigationTitle("Transfer profiles").navigationBarTitleDisplayMode(.inline)
        .fileExporter(isPresented: $exporting, document: ProfileArchive(library.macs), contentType: .json,
                      defaultFilename: "Orbit profiles") { result in
            if case .failure(let error) = result { self.error = error.localizedDescription }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let input = try FileHandle(forReadingFrom: url)
                defer { try? input.close() }
                let data = try input.read(upToCount: ProfileArchive.byteLimit + 1) ?? Data()
                review = try ProfileArchive.read(data, existing: library.macs)
                selected.removeAll()
            } catch { self.error = error.localizedDescription }
        }
        .problem($error)
    }
}
