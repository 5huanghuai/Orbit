import SwiftUI

struct PreviewPicker: View {
    let mac: Mac
    let library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 12)], spacing: 16) {
                ForEach(Wallpaper.allCases) { wallpaper in
                    Button {
                        do {
                            guard var current = library.macs.first(where: { $0.id == mac.id }) else { return }
                            current.wallpaper = wallpaper.rawValue
                            try library.previews.remove(current.id)
                            try library.save(current)
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    } label: {
                        VStack(spacing: 6) {
                            Image(wallpaper.rawValue).resizable().aspectRatio(4/3, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(alignment: .bottomTrailing) {
                                    if library.artwork(for: mac) == wallpaper && !library.previews.contains(mac.id) {
                                        Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette)
                                            .foregroundStyle(.white, Color.orbit).padding(6)
                                    }
                                }
                            Text(wallpaper.rawValue).font(.caption).foregroundStyle(.primary)
                        }
                    }.buttonStyle(.plain).accessibilityIdentifier("preview.\(wallpaper.rawValue)")
                }
            }.padding(20)
            Text("To use the desktop instead, choose Capture Screen in session controls, then Use as Preview.")
                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 20)
        }
        .navigationTitle("Connection Preview").navigationBarTitleDisplayMode(.inline)
        .toolbar { CloseButton() }.problem($error)
    }
}
