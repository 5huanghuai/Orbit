import SwiftUI
import QuickLook
import UniformTypeIdentifiers

extension FilesView {
    var controls: some View {
        VStack(spacing: 8) {
            if let message = browser.message {
                Text(message).font(.subheadline.weight(.medium)).padding(.horizontal, 17).padding(.vertical, 10)
                    .orbitGlass(Capsule()).accessibilityIdentifier("fileMessage")
            }
            if let folder = localFolders.first {
                VStack(alignment: .leading, spacing: 9) {
                    Label(folder.lastPathComponent, systemImage: "folder.fill")
                        .font(.headline).lineLimit(1).truncationMode(.middle)
                    Text("Copy to \(session.mac.name) · \(browser.path)").font(.subheadline).lineLimit(2)
                    Text("Includes hidden files. Links are skipped and existing files are kept.")
                        .font(.footnote).foregroundStyle(.secondary)
                    HStack {
                        Button("Cancel") { localFolders = [] }.buttonStyle(ActionStyle(primary: false, compact: true))
                        Button("Upload Folder") {
                            let urls = localFolders
                            localFolders = []
                            browser.upload(urls)
                        }.buttonStyle(ActionStyle(compact: true))
                    }
                }.padding(17).orbitPanel(24)
            } else if let status = browser.status {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("\(status.direction.rawValue) \(status.name)").font(.subheadline.bold()).lineLimit(1).truncationMode(.middle)
                        ProgressView(value: status.total == 0 ? nil : Double(status.completed), total: Double(max(1, status.total)))
                            .progressViewStyle(.linear)
                        Text(status.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    Button(action: browser.cancel) {
                        Image(systemName: "xmark.circle.fill").font(.title2).frame(width: 44, height: 44)
                    }.accessibilityLabel("Cancel transfer")
                }.padding(.leading, 18).padding(.trailing, 8).padding(.vertical, 14)
                    .orbitGlass(RoundedRectangle(cornerRadius: 24))
            } else if selecting {
                HStack {
                    Button("Select All") { selected = Set(visible.filter(\.transferable).map(\.id)) }
                        .padding(.horizontal, 14).frame(height: 46)
                    Spacer()
                    Button("Save to Files", systemImage: "square.and.arrow.down") {
                        save(browser.items.filter { selected.contains($0.id) })
                    }.disabled(selected.isEmpty || browser.busy).padding(.horizontal, 13)
                        .accessibilityIdentifier("saveSelection")
                }.font(.subheadline.weight(.semibold)).padding(4).orbitGlass(Capsule())
            } else {
                HStack(spacing: 10) {
                    Button {
                        if let previous = browser.history.last { browser.navigate(previous, back: true) }
                    } label: {
                        Image(systemName: "chevron.left").font(.headline).frame(width: 50, height: 50)
                            .orbitGlass(Circle(), interactive: true)
                    }.disabled(browser.history.isEmpty).accessibilityLabel("Back").accessibilityIdentifier("fileBack")
                    location
                    Menu {
                        Button("Upload Files", systemImage: "doc.badge.arrow.up") { upload = .files }
                        Button("Upload Folder", systemImage: "folder") { upload = .folder }
                        Button("New Folder", systemImage: "folder.badge.plus") { ask(.folder) }
                    } label: {
                        Image(systemName: "plus").font(.title3.weight(.semibold)).foregroundStyle(.white)
                            .frame(width: 50, height: 50)
                            .orbitGlass(Circle(), interactive: true, tint: Color.orbit)
                            .background(Color.orbit, in: Circle())
                    }.accessibilityLabel("Upload or create").accessibilityIdentifier("fileAdd")
                        .disabled(browser.path.isEmpty)
                }.disabled(browser.busy)
            }
        }.frame(maxWidth: 490).padding(.horizontal, 16).padding(.bottom, 8)
    }

    private var location: some View {
        Menu {
            Button("Home", systemImage: "house") { browser.navigate(".") }
            if browser.path != "/" {
                Button("Enclosing Folder", systemImage: "arrow.up") { browser.navigate((browser.path as NSString).deletingLastPathComponent) }
            }
            Button("Root", systemImage: "externaldrive") { browser.navigate("/") }
            Button("Go to Folder", systemImage: "arrow.right.folder") { ask(.path) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: browser.path == browser.home ? "house.fill" : "folder.fill").foregroundStyle(Color.action)
                Text(browser.path.isEmpty ? "Home" : browser.path).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                    .lineLimit(1).truncationMode(.head)
                Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }.padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 50).orbitGlass(Capsule(), interactive: true)
        }.accessibilityLabel("Location").accessibilityValue(browser.path).accessibilityIdentifier("fileLocation")
    }
}
