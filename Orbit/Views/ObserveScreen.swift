import SwiftUI
import rootshellVNC

/// Observe mode mounts no remote input or clipboard handlers.
struct ObserveScreen: View {
    let client: VNCSession
    let model: Session
    let inspector: () -> Void
    let close: () -> Void
    let zoomReset: UInt
    @State private var capture = VNCKeyboardCapture(isCaptured: false, automaticallyCapturesOnInteraction: false)
    let sizing: DesktopSizing
    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @GestureState private var zoom: CGFloat = 1
    @GestureState private var pan: CGSize = .zero

    var body: some View {
        GeometryReader { proxy in
            let current = min(6, max(1, scale * zoom))
            let layout = client.desktopLayout(in: proxy.size, fill: sizing == .fill)
            let position = bounded(CGSize(width: offset.width + pan.width, height: offset.height + pan.height),
                                   in: proxy.size, at: current)
            ZStack(alignment: .bottom) {
                RemoteDesktopView(session: client, keyboardCapture: capture, hostOwnsRecoveryChrome: true)
                    .hidesHUD(true)
                    .disabled(true).allowsHitTesting(false).accessibilityHidden(true)
                    .scaleEffect(current * layout.scale).offset(position)
                Color.clear.contentShape(Rectangle())
                    .gesture(MagnifyGesture().updating($zoom) { value, state, _ in state = value.magnification }
                        .onEnded { value in
                            scale = min(6, max(1, scale * value.magnification))
                            offset = bounded(offset, in: proxy.size, at: scale)
                        })
                    .simultaneousGesture(DragGesture().updating($pan) { value, state, _ in state = value.translation }
                        .onEnded { value in
                            offset = bounded(.init(width: offset.width + value.translation.width,
                                                   height: offset.height + value.translation.height),
                                             in: proxy.size, at: scale)
                        })
                    .onTapGesture(count: 2) { scale = scale > 1 ? 1 : 2; offset = .zero }
            }.clipped()
            .onChange(of: proxy.size) { recenter() }
            .onChange(of: layout.size) { recenter() }
        }
        .onChange(of: sizing) { recenter() }
        .onChange(of: zoomReset) { recenter() }
        .overlay(alignment: .bottom) {
            HStack(spacing: 10) {
                Button(action: close) { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .accessibilityLabel("Disconnect")
                ViewThatFits(in: .horizontal) {
                    Label("Observing", systemImage: "eye").font(.footnote.bold())
                    Image(systemName: "eye").accessibilityLabel("Observing")
                }
                Button(action: inspector) { Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44) }
                    .accessibilityLabel("Session controls")
                Button("Control") { model.changeMode(observe: false) }
                    .font(.subheadline.bold()).frame(minHeight: 44).foregroundStyle(.cyan)
            }.padding(.horizontal, 14).foregroundStyle(.white)
                .orbitGlass(Capsule())
                .padding(.vertical, 18)
        }.background(Color.black.ignoresSafeArea())
    }

    private func recenter() {
        scale = 1
        offset = .zero
    }

    private func bounded(_ point: CGSize, in size: CGSize, at zoom: CGFloat) -> CGSize {
        let source = client.desktopLayout(in: size, fill: sizing == .fill).size
        let x = max(0, (source.width * zoom - size.width) / 2)
        let y = max(0, (source.height * zoom - size.height) / 2)
        return .init(width: min(x, max(-x, point.width)), height: min(y, max(-y, point.height)))
    }
}
