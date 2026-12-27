import SwiftUI
import QuickLook
import UniformTypeIdentifiers

extension FilesView {
    func header(_ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(browser.title).font(.largeTitle.bold()).tracking(-0.7).lineLimit(1).truncationMode(.middle)
                        .minimumScaleFactor(0.75).accessibilityIdentifier("folderTitle")
                    Text(selecting ? "\(selected.count) selected" : "\(count) \(count == 1 ? "item" : "items")")
                        .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer(minLength: 0)
                if browser.loading { ProgressView() }
                if !selecting && !browser.path.isEmpty {
                    Button {
                        grid.toggle()
                    } label: {
                        Image(systemName: showGrid ? "list.bullet" : "square.grid.2x2")
                            .font(.system(size: 18, weight: .medium)).frame(width: 44, height: 44)
                            .orbitGlass(Circle(), interactive: true)
                    }.disabled(textSize.isAccessibilitySize)
                        .accessibilityLabel(showGrid ? "List View" : "Icon View")
                        .accessibilityIdentifier("fileLayout")
                    Button("Select") { selecting = true }
                        .font(.subheadline.weight(.semibold)).padding(.horizontal, 14)
                        .frame(minHeight: 44).orbitGlass(Capsule(), interactive: true)
                        .disabled(browser.busy).accessibilityIdentifier("selectFiles")
                }
            }
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search this folder", text: $query)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .accessibilityIdentifier("fileSearch")
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .accessibilityLabel("Clear search")
                }
            }.padding(.horizontal, 14).frame(minHeight: 44)
                .background(.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 15))
        }
    }

    func tile(_ item: RemoteItem, compact: Bool) -> some View {
        let checked = selected.contains(item.id)
        return Button {
            if selecting {
                if checked { selected.remove(item.id) } else { selected.insert(item.id) }
            } else { browser.open(item) }
        } label: {
            let icon = FileArtwork(item: item, size: compact ? 47 : 80)
            let name = Text(item.name).font(compact ? .body : .subheadline.weight(.medium))
                .foregroundStyle(.primary).lineLimit(compact ? 1 : 2).truncationMode(.middle)
            let detail = Text(compact ? item.subtitle : item.shortDetail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            if compact {
                HStack(spacing: 14) {
                    icon.frame(width: 47, height: 49)
                    VStack(alignment: .leading, spacing: 4) { name; detail }
                    Spacer(minLength: 1)
                    if selecting { checkmark(checked) }
                    else if item.folder { Image(systemName: "chevron.right").foregroundStyle(.tertiary).font(.caption.bold()) }

                }.padding(.vertical, 9).frame(maxWidth: .infinity).contentShape(Rectangle())
            } else {
                VStack(spacing: 4) {
                    icon.frame(height: 70)
                    name.multilineTextAlignment(.center)
                    if !item.folder { detail }
                }.padding(.horizontal, 3).padding(.vertical, 4)
                    .frame(maxWidth: .infinity, minHeight: item.folder ? 102 : 121, alignment: .top)
                    .background(checked ? Color.action.opacity(0.13) : Color.clear, in: RoundedRectangle(cornerRadius: 18))
                    .overlay(alignment: .topTrailing) { if selecting { checkmark(checked) } }
                    .contentShape(Rectangle())
            }
        }
        .buttonStyle(OrbitPress())
        .disabled(browser.busy || (selecting && !item.transferable))
        .accessibilityIdentifier("file." + item.name)
        .accessibilityLabel(item.name)
        .accessibilityValue(item.subtitle)
        .accessibilityAddTraits(checked ? .isSelected : [])
        .contextMenu {
            if item.transferable {
                Button(item.folder ? "Open" : "Quick Look", systemImage: item.folder ? "folder" : "eye") { browser.open(item) }
                Button("Save to Files", systemImage: "square.and.arrow.down") { save([item]) }
            }
            Button("Copy Path", systemImage: "doc.on.doc") {
                if let path = try? RemoteItem.child(item.name, of: browser.path) {
                    UIPasteboard.general.setItems([[UTType.plainText.identifier: path]],
                        options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
                }
            }
        }
    }

    private func checkmark(_ checked: Bool) -> some View {
        Image(systemName: checked ? "checkmark.circle.fill" : "circle")
            .font(.title2).symbolRenderingMode(.palette)
            .foregroundStyle(checked ? Color.white : Color.secondary, Color.action)
            .background(checked ? Color.action : .clear, in: Circle()).padding(3)
    }
}

private extension RemoteItem {
    var shortDetail: String {
        let value: String
        switch kind {
        case .folder: value = "Folder"
        case .file: value = size == 0 ? "0 bytes" : size.map(CopyStatus.size) ?? "File"
        case .link: value = "Symbolic link"
        case .other: value = "Special file"
        }
        return value
    }
    var subtitle: String {
        let value = shortDetail
        if let modified { return value + " · " + modified.formatted(date: .abbreviated, time: .omitted) }
        return value
    }
}

/// Keep folders distinguishable on custom backgrounds.
private struct FileArtwork: View {
    let item: RemoteItem
    let size: CGFloat
    private var glyph: String? {
        switch item.name.lowercased() {
        case "desktop": "desktopcomputer"
        case "documents": "doc.text.fill"
        case "music": "music.note"
        case "pictures", "photos": "photo.fill"
        case "movies", "videos": "film.fill"
        case "downloads": "arrow.down.circle.fill"
        case "projects", "developer", "code", "src": "chevron.left.forwardslash.chevron.right"
        case "public": "person.2.fill"
        default: nil
        }
    }

    private var document: (String, Color) {
        if item.kind == .link { return ("link", .gray) }
        let ext = (item.name as NSString).pathExtension.lowercased()
        if ext == "swift" { return ("swift", .orange) }
        if ["json","js","ts","rs","c","cpp","sh","py","go","css","html"].contains(ext) {
            return ("chevron.left.forwardslash.chevron.right", .indigo)
        }
        let type = UTType(filenameExtension: ext)
        if type?.conforms(to: .image) == true { return ("photo.fill", .teal) }
        if type?.conforms(to: .movie) == true { return ("play.rectangle.fill", .purple) }
        if type?.conforms(to: .audio) == true { return ("waveform", .pink) }
        if type?.conforms(to: .archive) == true { return ("archivebox.fill", .brown) }
        if type == .pdf { return ("doc.richtext.fill", .red) }
        return ("text.alignleft", .blue)
    }

    var body: some View {
        ZStack {
            if item.folder {
                RoundedRectangle(cornerRadius: size * 0.075)
                    .fill(Color(red: 0.12, green: 0.56, blue: 0.94))
                    .frame(width: size * 0.48, height: size * 0.24).offset(x: -size * 0.25, y: -size * 0.25)
                RoundedRectangle(cornerRadius: size * 0.09).fill(Color(red: 0.13, green: 0.6, blue: 0.98))
                    .frame(width: size * 0.98, height: size * 0.64).offset(y: size * 0.025)
                RoundedRectangle(cornerRadius: size * 0.055).fill(.white.opacity(0.9))
                    .frame(width: size * 0.91, height: size * 0.55).offset(y: size * 0.018)
                RoundedRectangle(cornerRadius: size * 0.086, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.53, green: 0.87, blue: 1), Color(red: 0.14, green: 0.64, blue: 0.99)], startPoint: .top, endPoint: .bottom))
                    .overlay { if let glyph {
                        Image(systemName: glyph).font(.system(size: size * 0.28, weight: .semibold))
                            .foregroundStyle(Color(red: 0.06, green: 0.41, blue: 0.76).opacity(0.68))
                    } }
                    .frame(width: size, height: size * 0.61).offset(y: size * 0.087)
            } else {
                RoundedRectangle(cornerRadius: size * 0.07)
                    .fill(LinearGradient(colors: [.white, Color(white: 0.94)], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: size * 0.07).stroke(.black.opacity(0.09), lineWidth: 0.5))
                    .overlay {
                        VStack(spacing: size * 0.09) {
                            Image(systemName: document.0).font(.system(size: size * 0.28, weight: .medium))
                            Text((item.name as NSString).pathExtension.uppercased()).font(.system(size: size * 0.12, weight: .bold))
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }.foregroundStyle(document.1)
                    }.frame(width: size * 0.64, height: size * 0.82)
            }
        }.frame(width: size, height: size * 0.85)
            .shadow(color: .black.opacity(0.12), radius: size * 0.048, y: size * 0.045)
            .accessibilityHidden(true)
    }
}
