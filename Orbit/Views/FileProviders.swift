import SwiftUI
import QuickLook
import UniformTypeIdentifiers

/// Do not retain provider URLs after the operation.
struct SystemPicker: UIViewControllerRepresentable {
    var types: [UTType] = []
    var multiple = false
    var export: FileBatch? = nil
    let completion: ([URL]) -> Void

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let owner: SystemPicker
        init(_ owner: SystemPicker) { self.owner = owner }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { owner.completion([]) }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            owner.completion(urls)
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker: UIDocumentPickerViewController
        if let export {
            picker = UIDocumentPickerViewController(forExporting: export.urls, asCopy: true)
        } else {
            picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false)
            picker.allowsMultipleSelection = multiple
        }
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
}

struct LocalPreview: View {
    let batch: FileBatch
    @Environment(\.dismiss) private var dismiss
    @State private var exporting = false
    @State private var loaded = false
    @State private var text: String?
    @State private var saved = false
    private var url: URL { batch.urls[0] }

    var body: some View {
        NavigationStack {
            Group {
                if !loaded { ProgressView() }
                else if let text {
                    if text.isEmpty {
                        ContentUnavailableView("Empty file", systemImage: "doc")
                    } else {
                        ScrollView([.horizontal, .vertical]) {
                            Text(verbatim: text)
                                .font(.system(.subheadline, design: .monospaced))
                                .textSelection(.enabled).lineSpacing(4).padding(20)
                                .fixedSize()
                                .accessibilityIdentifier("fileContents")
                        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                } else if QLPreviewController.canPreview(url as NSURL) {
                    QuickPreview(url: url)
                } else {
                    ContentUnavailableView("No Preview Available", systemImage: "doc",
                                           description: Text("Save a copy to Files to open it in another app."))
                }
            }
            .navigationTitle(url.lastPathComponent).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                Button {
                    exporting = true
                } label: {
                    Label(saved ? "Saved to Files" : "Save to Files", systemImage: saved ? "checkmark" : "square.and.arrow.down")
                        .font(.body.weight(.semibold)).padding(.horizontal, 26).frame(minHeight: 49)
                        .orbitGlass(Capsule(), interactive: true, tint: Color.orbit).foregroundStyle(.white)
                        .background(Color.orbit, in: Capsule())
                }.accessibilityIdentifier("exportFile").padding(.vertical, 10)
            }
            .sheet(isPresented: $exporting) {
                SystemPicker(export: batch) { urls in saved = !urls.isEmpty; exporting = false }
            }
        }
        .task {
            let source = url
            text = await Task.detached(priority: .userInitiated) { () -> String? in
                guard let bytes = try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                      bytes <= 1_048_576, let data = try? Data(contentsOf: source),
                      !data.contains(0) else { return nil }
                return String(data: data, encoding: .utf8)
            }.value
            loaded = true
        }
    }
}

private struct QuickPreview: UIViewControllerRepresentable {
    let url: URL
    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url as NSURL }
    }
    func makeCoordinator() -> Coordinator { Coordinator(url: url) }
    func makeUIViewController(context: Context) -> QLPreviewController {
        let viewer = QLPreviewController()
        viewer.dataSource = context.coordinator
        return viewer
    }
    func updateUIViewController(_ uiViewController: QLPreviewController, context: Context) {}
}
