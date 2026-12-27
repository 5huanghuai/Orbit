import Foundation
import NIOCore
import Observation
import UniformTypeIdentifiers

/// Each batch owns a private staging directory.
final class FileBatch: Identifiable, @unchecked Sendable {
    let id = UUID()
    let directory: URL
    let urls: [URL]
    let preview: Bool

    // Clean up files left behind by a previous process.
    private static let root: URL = {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("OrbitFiles", isDirectory: true)
        let abandoned = (try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        DispatchQueue.global(qos: .utility).async {
            for url in abandoned where UUID(uuidString: url.lastPathComponent) != nil {
                try? files.removeItem(at: url)
            }
        }
        return root
    }()

    init(names: [String], preview: Bool = false) throws {
        let destination = Self.root.appendingPathComponent(id.uuidString, isDirectory: true)
        directory = destination
        self.preview = preview
        urls = try names.map { name in
            _ = try RemoteItem.child(name, of: "/")
            return destination.appendingPathComponent(name)
        }
        try Self.makeDirectory(destination, intermediate: true)
    }

    static func makeDirectory(_ url: URL, intermediate: Bool = false) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: intermediate,
            attributes: [.protectionKey: FileProtectionType.complete])
    }

    deinit {
        let path = directory
        DispatchQueue.global(qos: .utility).async { try? FileManager.default.removeItem(at: path) }
    }
}

struct CopyStatus: Equatable, Sendable {
    enum Direction: String { case download = "Downloading", upload = "Uploading", preview = "Opening" }
    let direction: Direction
    let name: String
    var completed: UInt64 = 0
    var total: UInt64 = 0

    var detail: String {
        guard total > 0 else { return "Preparing…" }
        return "\(Self.size(completed)) of \(Self.size(total))"
    }
    static func size(_ value: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: value), countStyle: .file)
    }
}

/// Recursive transfers skip symlinks.
private struct FileCopy {
    let service: SFTP
    let progress: @Sendable (CopyStatus) async -> Void
    private(set) var omitted = 0
    private var remaining = 50_000

    init(service: SFTP, progress: @escaping @Sendable (CopyStatus) async -> Void) {
        self.service = service
        self.progress = progress
    }

    private mutating func count(_ depth: Int) throws {
        try Task.checkCancellation()
        guard depth < 64, remaining > 0 else { throw FileIssue.limit }
        remaining -= 1
    }

    mutating func receive(_ item: RemoteItem, from parent: String, to url: URL, preview: Bool, depth: Int = 0) async throws {
        try count(depth)
        let path = try RemoteItem.child(item.name, of: parent)
        let update = progress
        if item.folder {
            guard try await service.info(path).folder else { throw FileIssue.changed }
            try FileBatch.makeDirectory(url)
            await update(.init(direction: .download, name: item.name))
            for row in try await service.list(path) {
                if !row.transferable { omitted += 1; continue }
                try await receive(row, from: path, to: url.appendingPathComponent(row.name), preview: false, depth: depth + 1)
            }
        } else {
            guard item.kind == .file else { throw FileIssue.unsupported }
            let direction: CopyStatus.Direction = preview ? .preview : .download
            await update(.init(direction: direction, name: item.name))
            try await service.download(path, to: url) { transferred, length in
                await update(.init(direction: direction, name: item.name, completed: transferred, total: length))
            }
        }
    }

    // Coordinate reads with the file provider.
    private func snapshot(_ source: URL, to destination: URL) throws {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var result: Result<Void, Error>?
        NSFileCoordinator().coordinate(readingItemAt: source, options: .withoutChanges, error: &coordinationError) { url in
            result = Result {
                try Task.checkCancellation()
                let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey])
                guard values.isSymbolicLink != true, values.isRegularFile == true || values.isDirectory == true
                else { throw FileIssue.unsupported }
                try FileManager.default.copyItem(at: url, to: destination)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw FileIssue.missing }
        try result.get()
    }

    mutating func upload(_ urls: [URL], to parent: String) async throws -> [String] {
        var names = [String]()
        var existing = Set(try await service.list(parent).map { $0.name.lowercased() })
        for url in urls {
            try Task.checkCancellation()
            let name = url.lastPathComponent
            let batch = try FileBatch(names: [name])
            defer { withExtendedLifetime(batch) {} }
            await progress(.init(direction: .upload, name: name))
            try snapshot(url, to: batch.urls[0])
            let remoteName = RemoteBrowser.availableName(name, used: existing)
            existing.insert(remoteName.lowercased())
            try await send(batch.urls[0], name: remoteName, to: parent, depth: 0)
            names.append(remoteName)
        }
        return names
    }

    private mutating func send(_ url: URL, name: String, to parent: String, depth: Int) async throws {
        try count(depth)
        let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey])
        guard values.isSymbolicLink != true, values.isRegularFile == true || values.isDirectory == true else {
            if depth == 0 { throw FileIssue.unsupported }
            omitted += 1
            return
        }
        let path = try RemoteItem.child(name, of: parent)
        let update = progress
        await update(.init(direction: .upload, name: name))
        if values.isDirectory == true {
            try await service.makeDirectory(path)
            let children = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
            for child in children { try await send(child, name: child.lastPathComponent, to: path, depth: depth + 1) }
        } else {
            try await service.upload(url, to: path) { transferred, length in
                await update(.init(direction: .upload, name: name, completed: transferred, total: length))
            }
        }
    }
}

@MainActor @Observable
final class RemoteBrowser {
    let parent: Channel
    private(set) var home = ""
    private(set) var path = ""
    private(set) var items = [RemoteItem]()
    private(set) var loading = false
    private(set) var status: CopyStatus?
    private(set) var history = [String]()
    var message: String?
    var error: String?
    var prepared: FileBatch?
    @ObservationIgnored private var service: SFTP?
    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var closed = false
    @ObservationIgnored private var cancelRequested = false
    var busy: Bool { loading || status != nil }
    var title: String { path == home ? "Home" : path == "/" ? "Root" : (path as NSString).lastPathComponent }

    init(parent: Channel) {
        self.parent = parent
        navigate(".")
    }

    nonisolated static func availableName(_ name: String, used: Set<String>) -> String {
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        var candidate = name
        var suffix = 2
        while used.contains(candidate.lowercased()) {
            candidate = "\(stem) \(suffix)" + (ext.isEmpty ? "" : "." + ext)
            suffix += 1
        }
        return candidate
    }

    private func perform(_ initial: CopyStatus? = nil, work: @escaping @MainActor (SFTP) async throws -> Void) {
        guard !busy, !closed, prepared == nil else { return }
        message = nil
        error = nil
        loading = initial == nil
        status = initial
        cancelRequested = false
        operation = Task { [weak self] in
            guard let self else { return }
            defer {
                loading = false
                status = nil
                operation = nil
            }
            do {
                if service == nil {
                    let connected = try await SFTP.connect(parent)
                    if closed || Task.isCancelled { connected.close(); throw CancellationError() }
                    service = connected
                }
                guard let service else { throw FileIssue.unavailable }
                try await work(service)
            } catch {
                if let issue = error as? FileIssue, [.unavailable, .timeout, .invalid].contains(issue) {
                    service?.close()
                    service = nil
                }
                guard !closed else { return }
                if cancelRequested || Task.isCancelled {
                    message = initial?.direction == .upload ? "Cancelled. Completed items stay on the device." : "Cancelled"
                } else {
                    self.error = error.localizedDescription
                }
                if initial?.direction == .upload, !path.isEmpty, let service, !Task.isCancelled,
                   let refreshed = try? await service.list(path) { items = refreshed }
            }
        }
    }

    func navigate(_ destination: String, back: Bool = false) {
        perform { [self] service in
            if home.isEmpty { home = try await service.resolve(".") }
            let target = destination == "." ? home : try await service.resolve(destination)
            let rows = try await service.list(target)
            try Task.checkCancellation()
            if back { _ = history.popLast() }
            else if target != path && !path.isEmpty { history.append(path) }
            path = target
            items = rows
        }
    }

    func refresh() { navigate(path.isEmpty ? "." : path) }

    func open(_ item: RemoteItem) {
        do {
            if item.folder { navigate(try RemoteItem.child(item.name, of: path)) }
            else if item.kind == .file { download([item], preview: true) }
            else { throw FileIssue.unsupported }
        } catch { self.error = error.localizedDescription }
    }

    func createFolder(_ name: String) {
        perform { [self] service in
            guard !path.isEmpty, !name.trim.isEmpty else { throw FileIssue.invalidName }
            if items.contains(where: { $0.name == name }) { throw FileIssue.collision }
            try await service.makeDirectory(RemoteItem.child(name, of: path))
            items = try await service.list(path)
            message = "Created \(name)"
        }
    }

    private func copier(_ service: SFTP) -> FileCopy {
        FileCopy(service: service) { [weak self] value in await self?.update(value) }
    }
    private func update(_ value: CopyStatus) {
        if !closed && !cancelRequested {
            if let current = status, current.name == value.name,
               value.total != 0 && value.completed < value.total,
               current.total == value.total && value.completed >= current.completed,
               value.completed - current.completed < value.total / 500 { return }
            status = value
        }
    }

    func upload(_ urls: [URL]) {
        guard let first = urls.first, !path.isEmpty else { return }
        perform(.init(direction: .upload, name: first.lastPathComponent)) { [self] service in
            var job = copier(service)
            let names = try await job.upload(urls, to: path)
            try Task.checkCancellation()
            items = try await service.list(path)
            message = (names.count == 1 ? "Uploaded \(names[0])" : "Uploaded \(names.count) items") +
                (job.omitted > 0 ? " · \(job.omitted) links or special files skipped" : "")
        }
    }

    func download(_ chosen: [RemoteItem], preview: Bool = false) {
        guard let first = chosen.first, !path.isEmpty else { return }
        perform(.init(direction: preview ? .preview : .download, name: first.name)) { [self] service in
            var job = copier(service)
            let batch = try FileBatch(names: chosen.map(\.name), preview: preview)
            for (item, local) in zip(chosen, batch.urls) {
                try await job.receive(item, from: path, to: local, preview: preview)
            }
            try Task.checkCancellation()
            if job.omitted > 0 { message = "\(job.omitted) links or special files skipped" }
            prepared = batch
        }
    }

    func cancel() {
        cancelRequested = true
        operation?.cancel()
    }

    func conceal() {
        cancel()
        prepared = nil
    }

    func close() {
        closed = true
        conceal()
        service?.close()
        service = nil
    }
}
