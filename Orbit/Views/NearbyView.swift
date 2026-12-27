import SwiftUI
import LocalAuthentication
import NIOSSH

struct NearbyView: View {
    let active: Bool
    let saved: [Mac]
    var tailscale: (() -> Void)? = nil
    let edit: (Mac) -> Void
    @State private var scanner = Discovery()
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @State private var visible = false
    private var browsing: Bool { active && visible && phase == .active }

    var body: some View {
        ScrollView {
            VStack(spacing: 19) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 38, weight: .medium))
                    .symbolEffect(.variableColor.iterative, isActive: active && !reduced)
                    .foregroundStyle(Color.action).frame(width: 88, height: 88)
                    .orbitGlass(Circle()).accessibilityHidden(true)
                    .padding(.top, scanner.macs.isEmpty ? 55 : 10)
                if let tailscale {
                    Button("Tailscale Devices", systemImage: "point.3.connected.trianglepath.dotted", action: tailscale)
                        .buttonStyle(.bordered).accessibilityIdentifier("nearbyTailnet")
                }
                Text(scanner.message).font(.body).multilineTextAlignment(.center)
                    .foregroundStyle(.primary.opacity(0.78)).frame(maxWidth: 280)
                Button("Scan Again", systemImage: "arrow.clockwise") {
                    if browsing { scanner.refresh() }
                }.buttonStyle(.bordered).accessibilityIdentifier("rescanNearby")
                    .accessibilityValue("Scan \(scanner.scan)")
                    .disabled(!browsing)
                if scanner.denied, let url = URL(string: UIApplication.openSettingsURLString) {
                    Link("Open Orbit Settings", destination: url)
                }
                let nearby = scanner.macs
                let known = Set(nearby.filter {
                    Discovery.alreadyAdded($0, address: scanner.numericAddress(for: $0), saved: saved)
                }.map(\.id))
                results(nearby.filter { !known.contains($0.id) }, added: false)
                results(nearby.filter { known.contains($0.id) }, added: true)
                Button("Enter Address Manually", systemImage: "plus") { edit(Mac()) }
                    .buttonStyle(ActionStyle(primary: false)).frame(maxWidth: 297).padding(.top, 5)
            }
            .animation(reduced ? nil : .smooth(duration: 0.33), value: scanner.macs.map(\.id))
            .frame(maxWidth: 590).padding(.horizontal, 20).padding(.bottom, 44)
            .frame(maxWidth: .infinity)
        }.background { OrbitBackdrop() }.navigationTitle("Nearby")
        .refreshable { if browsing { scanner.refresh() } }
        .onAppear { visible = true }
        .onChange(of: browsing, initial: true) { _, shouldScan in
            if shouldScan { scanner.start() } else { scanner.stop() }
        }
        .onDisappear { visible = false; scanner.stop() }
    }

    @ViewBuilder private func results(_ devices: [Mac], added: Bool) -> some View {
        if !devices.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(added ? "Already added" : "New devices").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                if added {
                    Text("Tap a device to add another connection.").font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(devices) { mac in
                    let address = scanner.numericAddress(for: mac)
                    Button { choose(mac) } label: {
                        HStack(spacing: 14) {
                            DeviceIcon(model: mac.hardware, wallpaper: mac.cover).frame(width: 72, height: 51)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(mac.name).font(.headline).foregroundStyle(.primary)
                                Text(mac.local).font(.subheadline).foregroundStyle(.secondary)
                                    .lineLimit(1).truncationMode(.middle)
                                if let address {
                                    Text(address).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(Color.action)
                        }.padding(14).contentShape(Rectangle()).orbitPanel(24)
                    }.buttonStyle(OrbitPress())
                        .accessibilityHint(added ? "Add another connection" : "Add device")
                        .contextMenu {
                            Button("Use \(mac.local)") { choose(mac) }
                            if let address {
                                Button("Use \(address)") {
                                    var selected = mac
                                    selected.local = address
                                    choose(selected)
                                }
                            }
                        }
                }

            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func choose(_ device: Mac) {
        var copy = device
        copy.id = UUID()
        edit(copy)
    }
}
