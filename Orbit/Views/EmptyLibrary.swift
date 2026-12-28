import SwiftUI

struct EmptyLibrary: View {
    let add: () -> Void
    let nearby: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var appeared = false

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { viewport in
            let size = viewport.size
            let wide = size.width > 590 && size.height < 440 && !typeSize.isAccessibilitySize
            let layout = wide ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(VStackLayout(spacing: 18))
            ScrollView {
                layout {
                    artwork
                        .scaleEffect(min(1, size.width / (wide ? 760 : 345)))
                        .frame(width: wide ? min(320, size.width * 0.40) : nil)
                    VStack(spacing: 0) {
                        Text("Connect to your computer")
                            .font(wide ? .title2.bold() : .title.bold()).tracking(-0.65)
                        Text("Find a Mac or Linux computer nearby or on Tailscale.")
                            .font(wide ? .subheadline : .body).foregroundStyle(.primary.opacity(0.77))
                            .frame(maxWidth: 294).padding(.top, 9)
                        VStack(spacing: wide ? 8 : 12) {
                            Button(action: add) { Label("Add a Computer", systemImage: "plus") }
                                .buttonStyle(ActionStyle(compact: wide)).accessibilityIdentifier("add")
                            Button(action: nearby) { Label("Find Nearby", systemImage: "dot.radiowaves.left.and.right") }
                                .buttonStyle(ActionStyle(primary: false, compact: wide))
                        }.orbitCluster().frame(maxWidth: 262).padding(.top, wide ? 16 : 28)
                    }
                }
                .padding(.horizontal, 18).padding(.top, 12).padding(.bottom, wide ? 12 : 46)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: size.height)
            }.scrollBounceBehavior(.basedOnSize)
        }
    }

    private var artwork: some View {
        ZStack {
            DeviceIcon(model: .iMac, wallpaper: .pacific).frame(width: 226)
                .offset(x: -19, y: -19)
            DeviceIcon(model: .studio).frame(width: 108)
                .offset(x: appeared || reduced ? -95 : -49, y: 41)
            DeviceIcon(model: .macBookPro, wallpaper: .iris).frame(width: 158)
                .offset(x: appeared || reduced ? 72 : 26, y: 28)
            DeviceIcon(model: .dgxSpark).frame(width: 104)
                .offset(x: -30, y: appeared || reduced ? 70 : 45)
        }
        .frame(height: 188).shadow(color: .black.opacity(0.14), radius: 9, y: 8)
        .accessibilityHidden(true)
        .onAppear { withAnimation(reduced ? nil : .spring(duration: 0.8, bounce: 0.17)) { appeared = true } }
    }
}
