import SwiftUI
import UniformTypeIdentifiers

private extension DeviceFolder.Emblem {
    var title: String {
        switch self {
        case .folder: "Folder"
        case .macs: "Macs"
        case .servers: "Servers"
        case .inference: "Inference"
        case .development: "Development"
        case .home: "Home"
        }
    }
}

struct FolderBadge: View {
    let folder: DeviceFolder
    let side: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.29, style: .continuous)
        Image(systemName: folder.emblem.rawValue)
            .font(.system(size: side * 0.50, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: side, height: side)
            .background(folder.tint.color.gradient, in: shape)
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .clear],
                startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
            .shadow(color: folder.tint.color.opacity(0.23), radius: side * 0.14, y: side * 0.08)
            .accessibilityHidden(true)
    }
}

struct FolderEditor: View {
    let library: Library
    let original: DeviceFolder?
    @State private var draft: DeviceFolder
    @State private var error: String?
    @State private var filter = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var textSize
    @FocusState private var nameFocused: Bool

    init(library: Library, folder: DeviceFolder, editing: Bool) {
        self.library = library
        original = editing ? folder : nil
        _draft = State(initialValue: folder)
    }

    private var devices: [Mac] {
        library.macs.filter { item in
            filter.trim.isEmpty || [item.name, item.local, item.tailscale, item.hardware.title]
                .contains { $0.localizedStandardContains(filter.trim) }
        }
    }
    private var moved: Int {
        library.folders.filter { $0.id != draft.id }.reduce(0) {
            $0 + $1.members.intersection(draft.members).count
        }
    }
    private var issue: String? { draft.issue(in: library.folders) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 21) {
                customization
                if !library.macs.isEmpty {
                    deviceSelection
                } else {
                    Text("Add connections from the folder after you create it.")
                        .font(.subheadline).foregroundStyle(.secondary).padding(.horizontal, 5)
                }
            }.padding(.horizontal, 18).padding(.vertical, 16).frame(maxWidth: 580).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background { OrbitBackdrop(quiet: true) }
        .navigationTitle(original == nil ? "New Folder" : "Edit Folder")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(original == nil ? "Create" : "Save") {
                    do { try library.saveFolder(draft, editing: original); dismiss() }
                    catch { self.error = error.localizedDescription }
                }.disabled(issue != nil).accessibilityIdentifier("saveFolder")
            }
        }
        .problem($error)
        .sensoryFeedback(.selection, trigger: draft.tint)
        .sensoryFeedback(.selection, trigger: draft.emblem)
    }

    private var customization: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 13) {
                FolderBadge(folder: draft, side: 56)
                    .animation(reduced ? nil : .smooth(duration: 0.28), value: draft.tint)
                    .contentTransition(reduced ? .identity : .symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 4) {
                    TextField("Folder name", text: $draft.name)
                        .font(.title3.bold()).submitLabel(.done).focused($nameFocused)
                        .textInputAutocapitalization(.words).autocorrectionDisabled()
                        .accessibilityIdentifier("folderName")
                    Text(draft.countLabel).foregroundStyle(.secondary).font(.subheadline)
                        .contentTransition(.numericText())
                }
                if !draft.name.isEmpty && nameFocused {
                    Button { draft.name = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .accessibilityLabel("Clear folder name")
                }
            }
            if let issue, !draft.name.trim.isEmpty { Text(issue).font(.footnote).foregroundStyle(.red) }
            Divider()
            HStack(spacing: 0) {
                ForEach(DeviceFolder.Tint.allCases, id: \.self) { tint in
                    let current = draft.tint == tint
                    Button { draft.tint = tint } label: {
                        Circle().fill(tint.color.gradient).frame(width: 29, height: 29)
                            .overlay { if current { Image(systemName: "checkmark").font(.subheadline.bold()).foregroundStyle(.white) } }
                            .padding(3).overlay(Circle().stroke(tint.color.opacity(current ? 1 : 0), lineWidth: 2))
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel(tint.rawValue.capitalized).accessibilityIdentifier("folderTint." + tint.rawValue)
                    .accessibilityAddTraits(current ? .isSelected : [])
                }
            }
            HStack(spacing: 0) {
                ForEach(DeviceFolder.Emblem.allCases, id: \.self) { emblem in
                    let current = draft.emblem == emblem
                    Button { draft.emblem = emblem } label: {
                        Image(systemName: emblem.rawValue).font(.system(size: 18, weight: .medium))
                            .foregroundStyle(current ? .white : Color.primary)
                            .frame(width: 36, height: 36)
                            .background(current ? draft.tint.color : Color.primary.opacity(0.065), in: Circle())
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel(emblem.title).accessibilityIdentifier("folderIcon." + emblem.title)
                    .accessibilityAddTraits(current ? .isSelected : [])
                }
            }
            if original == nil && draft.name.isEmpty {
                Divider()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach([DeviceFolder.Emblem.macs, .servers, .inference], id: \.self) { option in
                            Button(option.title) { suggest(option) }
                                .font(.subheadline.weight(.medium)).padding(.horizontal, 13).frame(minHeight: 36)
                                .background(Color.action.opacity(0.1), in: Capsule()).foregroundStyle(Color.action)
                                .accessibilityIdentifier("suggest." + option.title)
                        }
                    }
                }
            }
        }
        .buttonStyle(.plain).padding(17).orbitPanel(26)
    }

    private func suggest(_ option: DeviceFolder.Emblem) {
        nameFocused = false
        draft.name = option.title
        draft.emblem = option
        draft.tint = option == .inference ? .violet : option == .servers ? .mint : .blue
        guard draft.members.isEmpty else { return }
        for mac in library.macs where library.folder(for: mac.id) == nil {
            let matches = switch option {
            case .macs: mac.platform == "macOS" || (!mac.linux && mac.hardware != .display)
            case .inference: mac.hardware.isSpark
            case .servers: !mac.hardware.isSpark && (mac.linux || mac.name.localizedCaseInsensitiveContains("server"))
            default: false
            }
            if matches { draft.members.insert(mac.id) }
        }
    }

    private var deviceSelection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Devices").font(.headline)
                Spacer()
                let ids = Set(devices.map(\.id))
                let all = ids.isSubset(of: draft.members)
                Button(all ? "Deselect All" : "Select All") {
                    if all { draft.members.subtract(ids) } else { draft.members.formUnion(ids) }
                }.font(.subheadline.weight(.medium)).disabled(ids.isEmpty)
            }.padding(.horizontal, 5)
            if library.macs.count > 6 {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Find a device", text: $filter).textInputAutocapitalization(.never)
                        .autocorrectionDisabled().accessibilityIdentifier("folderSearch")
                    if !filter.isEmpty {
                        Button { filter = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .accessibilityLabel("Clear search")
                    }
                }.padding(.horizontal, 14).frame(minHeight: 44).orbitPanel(16)
            }
            if moved > 0 {
                Text(moved == 1 ? "One device will move from its current folder." : "\(moved) devices will move from their current folders.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 5)
            }
            if devices.isEmpty {
                ContentUnavailableView.search(text: filter)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(devices) { mac in
                        selectionRow(mac)
                        if mac.id != devices.last?.id { Divider().padding(.leading, 85) }
                    }
                }.orbitPanel(23)
            }
        }
    }

    private func selectionRow(_ mac: Mac) -> some View {
        let selected = draft.members.contains(mac.id)
        return Button {
            nameFocused = false
            withAnimation(reduced ? nil : .snappy(duration: 0.23)) {
                if selected { draft.members.remove(mac.id) } else { draft.members.insert(mac.id) }
            }
        } label: {
            HStack(spacing: 12) {
                if !textSize.isAccessibilitySize {
                    DeviceIcon(model: mac.hardware, wallpaper: library.artwork(for: mac))
                        .frame(width: 61, height: 45).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(mac.name).font(.body.weight(.medium)).lineLimit(2)
                    if let other = library.folder(for: mac.id), other.id != draft.id {
                        Label(other.name, systemImage: other.emblem.rawValue).font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(mac.address(mac.routes().first ?? mac.preferred))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title2).foregroundStyle(selected ? draft.tint.color : Color.secondary.opacity(0.60))
                    .contentTransition(reduced ? .identity : .symbolEffect(.replace))
            }.padding(.horizontal, 13).padding(.vertical, 10).contentShape(Rectangle())
        }.buttonStyle(OrbitPress())
            .accessibilityIdentifier("folderDevice." + mac.name).accessibilityAddTraits(selected ? .isSelected : [])
    }
}
