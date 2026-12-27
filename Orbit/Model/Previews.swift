import SwiftUI
import ImageIO

enum Wallpaper: String, CaseIterable, Identifiable {
    case pacific = "Pacific", sierra = "Sierra", petal = "Petal", inlet = "Inlet"
    case iris = "Iris", alpine = "Alpine", jade = "Jade", sonora = "Sonora"
    var id: Self { self }
    static func at(_ index: Int) -> Self { allCases[index % allCases.count] }
}

/// Store only previews the user explicitly saves.
@MainActor @Observable
final class PreviewStore {
    private let folder: URL
    private(set) var revision = 0
    init(folder: URL = URL.applicationSupportDirectory.appending(path: "ConnectionPreviews", directoryHint: .isDirectory)) {
        self.folder = folder
    }

    private func path(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".jpg") }

    func contains(_ id: UUID) -> Bool {
        _ = revision
        return FileManager.default.fileExists(atPath: path(id).path)
    }

    func read(_ id: UUID) async -> UIImage? {
        let url = path(id)
        let data = await Task.detached(priority: .userInitiated) { try? Data(contentsOf: url) }.value
        return data.flatMap { UIImage(data: $0) }
    }

    func save(_ image: UIImage, for id: UUID) throws {
        let source = image.size
        guard source.width > 0, source.height > 0 else { throw CocoaError(.fileWriteUnknown) }
        let scale = min(1, 960 / max(source.width, source.height))
        let size = CGSize(width: source.width * scale, height: source.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let data = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.90) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        var dir = folder
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try dir.setResourceValues(values)
        try data.write(to: path(id), options: [.atomic, .completeFileProtection])
        revision += 1
    }

    func remove(_ id: UUID) throws {
        if contains(id) {
            try FileManager.default.removeItem(at: path(id))
            revision += 1
        }
    }
}

struct ComputerImage: View {
    let mac: Mac
    var wallpaper: Wallpaper? = nil
    @Environment(PreviewStore.self) private var store
    @State private var preview: UIImage?
    @Environment(\.scenePhase) private var phase

    var body: some View {
        GeometryReader { geo in
            Group {
                if let preview, phase == .active {
                    Image(uiImage: preview).resizable()
                } else {
                    Image((wallpaper ?? mac.cover).rawValue).resizable()
                }
            }
            .scaledToFill().frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .task(id: "\(mac.id)-\(store.revision)-\(phase == .active)") {
            preview = nil
            guard phase == .active, store.contains(mac.id) else { return }
            let loaded = await store.read(mac.id)
            if !Task.isCancelled { preview = loaded }
        }
        .accessibilityHidden(true)
    }
}
