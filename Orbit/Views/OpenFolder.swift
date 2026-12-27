import SwiftUI
import UniformTypeIdentifiers

/// The native presentation owns focus and interactive dismissal.
struct OpenFolder<Content: View>: View {
    let folder: DeviceFolder
    let devices: [Mac]
    let list: Bool
    let compact: Bool
    let close: () -> Void
    let edit: () -> Void
    let add: () -> Void
    let remove: () -> Void
    @ViewBuilder let device: (Mac, Bool) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.colorScheme) private var scheme
    @GestureState private var pull: CGFloat = 0
    @State private var measured = CGSize.zero

    var body: some View {
        ZStack {
            Color.black.opacity(scheme == .dark ? 0.36 : 0.18)
                .ignoresSafeArea().contentShape(Rectangle()).onTapGesture(perform: close)
                .accessibilityHidden(true)
            GeometryReader { geo in
                let space = SessionPanes(geo).primary
                let useList = list || textSize.isAccessibilitySize || space.width < 300
                let minimum: CGFloat = compact ? 105 : 148
                let available = min(4, max(1, Int((space.width - 46) / (minimum + 12))))
                let rowsNeeded = max(1, (devices.count + available - 1) / available)
                let columns = max(1, (devices.count + rowsNeeded - 1) / rowsNeeded)
                let cap: CGFloat = useList ? 550 : max(370, CGFloat(columns) * (compact ? 152 : 190) + 25)
                let width = min(max(1,space.width - 28), cap)
                let cell = min(209, max(1, (width - 32 - CGFloat(columns - 1) * 12) / CGFloat(columns)))
                let rowHeight = useList ? (textSize.isAccessibilitySize ? 147.0 : 72.0) : cell / GalleryTileMetrics.gridRatio + (compact ? 79 : 63)
                let rows = useList ? devices.count : (devices.count + columns - 1) / columns
                let estimate = CGFloat(rows) * rowHeight + CGFloat(max(0,rows-1)) * 12
                let contentHeight = abs(measured.width - width + 32) < 1 && measured.height > 0 ? measured.height : estimate
                VStack(spacing: 14) {
                    header
                    if devices.isEmpty {
                        emptyState
                    } else {
                        ScrollView {
                            if useList {
                                LazyVStack(spacing: 10) {
                                    ForEach(devices) { mac in device(mac, true) }
                                }
                            } else {
                                LazyVGrid(columns: Array(repeating: GridItem(.flexible(maximum: 209), spacing: 12), count: columns), spacing: 12) {
                                    ForEach(devices) { mac in device(mac, false) }
                                }
                            }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .onScrollGeometryChange(for: CGSize.self, of: { $0.contentSize }) { _, new in
                            if new.height.isFinite && new.height > 1 { measured = new }
                        }
                        .frame(height: max(76, min(contentHeight + 2, space.height - 155)))
                    }
                }
                .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 19)
                .frame(width: width)
                .background {
                    FolderSurface(tint: folder.tint.color, radius: 35, expanded: true)
                        .shadow(color: .black.opacity(0.19), radius: 35, y: 17)
                }
                .offset(y: reduced ? 0 : pull * 0.66)
                .position(x: space.midX, y: space.midY)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, close)
    }

    private var header: some View {
        HStack(spacing: 9) {
            FolderBadge(folder: folder, side: 43)
            VStack(alignment: .leading, spacing: 2) {
                Text(folder.name).font(.title2.bold()).tracking(-0.4)
                    .lineLimit(2).minimumScaleFactor(0.74).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("openFolderName")
                Text(folder.countLabel).font(.subheadline).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Menu {
                Button("Edit Folder", systemImage: "slider.horizontal.3", action: edit)
                    .accessibilityIdentifier("editOpenFolder")
                Button("New Connection", systemImage: "plus", action: add)
                    .accessibilityIdentifier("newFolderConnection")
                Divider()
                Button("Remove Folder", systemImage: "folder.badge.minus", role: .destructive, action: remove)
            } label: { Image(systemName: "ellipsis").font(.headline).frame(width: 44, height: 44).orbitGlass(Circle(), interactive: true) }
                .accessibilityLabel("Folder actions").accessibilityIdentifier("openFolderOptions")
            Button(action: close) {
                Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 44, height: 44)
                    .orbitGlass(Circle(), interactive: true)
            }.accessibilityLabel("Close folder").accessibilityIdentifier("closeFolder")
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 14).updating($pull) { value, state, _ in
            state = max(0, value.translation.height)
        }.onEnded { if $0.predictedEndTranslation.height > 125 { close() } })
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "folder.badge.plus").font(.system(size: 42)).foregroundStyle(folder.tint.color)
            Button("Choose Devices", action: edit).buttonStyle(ActionStyle(compact: true))
            Button("New Connection", action: add).font(.subheadline.weight(.semibold))
        }.padding(.vertical, 12).frame(maxWidth: 248)
    }
}
