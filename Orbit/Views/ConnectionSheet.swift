import SwiftUI

struct ConnectionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme
    let mac: Mac
    let wallpaper: Wallpaper
    let launch: (Launch) -> Void
    @State private var route: Route?
    @Namespace private var selection

    init(mac: Mac, wallpaper: Wallpaper, initialRoute: Route? = nil, launch: @escaping (Launch) -> Void) {
        self.mac = mac
        self.wallpaper = wallpaper
        self.launch = launch
        _route = State(initialValue: initialRoute)
    }

    private var compactHeight: CGFloat {
        var height: CGFloat = 744
        if mac.routes().count == 1 { height -= 94 }
        if mac.username.isEmpty { height -= 22 }
        return height
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                DeviceIcon(model: mac.hardware, wallpaper: wallpaper)
                    .frame(width: 165, height: 110).shadow(color: .black.opacity(0.16), radius: 8, y: 6)
                    .accessibilityHidden(true)
                Text(mac.name).font(.title2.bold()).multilineTextAlignment(.center).padding(.top, 3)
                if !mac.username.isEmpty {
                    Text(mac.username).font(.subheadline).foregroundStyle(.secondary).padding(.top, 2)
                }

                VStack(spacing: 0) {
                    if mac.offersScreen { action("Screen Sharing", .desktop) }
                    else { action("Set Up Screen", .tools) }
                    Divider().padding(.leading, 68)
                    action("SSH", .terminal)
                    Divider().padding(.leading, 68)
                    action("Files", .files)
                    Divider().padding(.leading, 68)
                    action("Tern", .tern)
                    action("Oh My Pi", .workspaces, omp: true)
                    if mac.offersScreen {
                        Divider().padding(.leading, 68)
                        action("Device Tools", .tools)
                    }
                }
                .padding(.vertical, 3).orbitPanel(26).padding(.top, 20)
                .padding(.bottom, 16)
                VStack(spacing: 0) {
                    if mac.routes().count > 1 {
                        routeChoice(nil, "Automatic", "\(mac.preferred.rawValue) first")
                    }
                    ForEach(mac.routes()) { item in
                        routeChoice(item, item.rawValue, mac.address(item))
                    }
                }
                .padding(5)
                .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 28))
                .sensoryFeedback(.selection, trigger: route)
                if !mac.offersScreen {
                    Label("SSH and Files are ready to configure", systemImage: "lock.shield").font(.footnote)
                        .foregroundStyle(.secondary).padding(.top, 14)
                } else if mac.options.tunnel {
                    Label("Screen Sharing uses SSH", systemImage: "lock.shield").font(.footnote)
                        .foregroundStyle(.primary.opacity(0.70)).padding(.top, 14)
                } else {
                    Label("Direct screen · \((route ?? mac.routes().first ?? mac.preferred).rawValue) only", systemImage: "exclamationmark.shield")
                        .font(.footnote).foregroundStyle(.primary).padding(.top, 14)
                }
            }.padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 18)
                .frame(maxWidth: 480).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background {
            Color.sky.opacity(opaque ? 1 : 0.74).ignoresSafeArea()
            if !opaque {
                Image(wallpaper.rawValue).resizable().scaledToFill().blur(radius: 32)
                    .opacity(scheme == .dark ? 0.40 : 0.25)
                    .mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .center))
                    .ignoresSafeArea()
            }
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(compactHeight), .large])
        .presentationDragIndicator(.visible)
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 16, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .background(Color.surface.opacity(0.66), in: Circle())
                    .orbitGlass(Circle(), interactive: true)
                    .frame(width: 48, height: 48).contentShape(Circle())
            }.buttonStyle(OrbitPress()).padding(12).accessibilityLabel("Close")
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private func action(_ title: String, _ service: Service, omp: Bool = false) -> some View {
        Button {
            launch(Launch(mac: mac, service: service, only: route, openOMP: omp))
        } label: {
            HStack(spacing: 13) {
                if omp {
                    Image(systemName: "arrow.turn.down.right")
                        .font(.callout.weight(.medium)).foregroundStyle(.secondary).frame(width: 38)
                }
                ConnectionIcon(service: service, omp: omp, size: omp ? 30 : 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.body.weight(.medium))
                    if service == .tools {
                        Text("Apps and screen setup").font(.caption).foregroundStyle(.secondary)
                    } else if service == .tern {
                        Text(mac.usesWorkspaceTern ? "Persistent SSH" : "Open on Mac").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if omp && !typeSize.isAccessibilitySize {
                    Text("OMP").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16).padding(.vertical, 7)
            .frame(minHeight: omp ? 50 : 58).contentShape(Rectangle())
        }
        .buttonStyle(OrbitPress())
        .accessibilityLabel(omp ? "Oh My Pi in Tern" : title)
        .accessibilityIdentifier("connect.\(omp ? "OMP" : service.rawValue)")
    }

    private func routeChoice(_ candidate: Route?, _ title: String, _ caption: String) -> some View {
        let active = route == candidate || mac.routes().count == 1
        return Button {
            withAnimation(reduced ? nil : .spring(duration: 0.39, bounce: 0.14)) { route = candidate }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: candidate?.symbol ?? "arrow.triangle.branch")
                    .foregroundStyle(active ? Color.action : .secondary).frame(width: 26)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        Text(title).font(.subheadline.weight(.medium)).fixedSize()
                        Spacer(minLength: 2)
                        Text(caption).font(.footnote).foregroundStyle(.secondary).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.subheadline.weight(.medium))
                        Text(caption).font(.footnote).foregroundStyle(.secondary)
                            .lineLimit(2).truncationMode(.middle)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                if active {
                    Image(systemName: "checkmark").font(.footnote.bold()).foregroundStyle(Color.action)
                        .transition(.opacity)
                }
            }
            .padding(.vertical, 6).padding(.horizontal, 12).frame(minHeight: 47)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: 23, style: .continuous)
                        .fill(Color.surface.opacity(opaque ? 1 : 0.84))
                        .overlay(RoundedRectangle(cornerRadius: 23).strokeBorder(.white.opacity(0.22)))
                        .shadow(color: .black.opacity(0.09), radius: 4, y: 2)
                        .matchedGeometryEffect(id: "route", in: selection)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier("route.\(title)")
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
