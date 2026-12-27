import SwiftUI
import rootshellVNC

extension RemoteInputGesture {
    var title: String {
        switch self {
        case .swipeUp: "Swipe up"
        case .swipeDown: "Swipe down"
        case .swipeLeft: "Swipe left"
        case .swipeRight: "Swipe right"
        case .pencilDoubleTap: "Double-tap"
        case .pencilSqueeze: "Squeeze"
        }
    }
    var icon: String {
        switch self {
        case .swipeUp: "arrow.up"
        case .swipeDown: "arrow.down"
        case .swipeLeft: "arrow.left"
        case .swipeRight: "arrow.right"
        case .pencilDoubleTap: "pencil.tip"
        case .pencilSqueeze: "hand.pinch"
        }
    }
}

struct GestureControlsView: View {
    @Binding var input: RemoteControls
    let detectedMac: Bool
    private var mac: Bool { input.macOverride ?? detectedMac }
    @State private var reset = false
    @State private var practice: RemoteInputGesture = .swipeUp

    var body: some View {
        Form {
            Section {
                GestureRehearsal(input: input, mac: mac, direction: $practice)
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            } footer: {
                Text("Practice here with one or three fingers without sending input. On the desktop, use three fingers anywhere or tap ⌘ and swipe the one-finger pad.")
            }
            Section {
                mapping(.swipeUp)
                mapping(.swipeDown)
                mapping(.swipeLeft)
                mapping(.swipeRight)
            } header: { Text("Three-finger swipes") } footer: {
                if mac {
                    Text("In App Switcher, swipe across the display or tap the arrows to choose an app, then tap Open. Use the standard macOS shortcuts for Mission Control and Spaces.")
                } else {
                    Text("Mac shortcuts are off for this connection. Assign local controls, or choose macOS under Keyboard for a Mac using standard VNC.")
                }
            }
            Section {
                mapping(.pencilDoubleTap)
                mapping(.pencilSqueeze)
            } header: { Text("Apple Pencil") } footer: {
                Text("Pencil points and drags directly even in trackpad mode. Double-tap after touching the screen or while hovering. Squeeze requires Apple Pencil Pro. Orbit respects disabled system gestures.")
            }
            Section {
                Picker("Shortcuts", selection: $input.macOverride) {
                    Text(detectedMac ? "Automatic · macOS" : "Automatic · Standard").tag(nil as Bool?)
                    Text("macOS").tag(true as Bool?)
                    Text("Standard VNC").tag(false as Bool?)
                }.accessibilityIdentifier("shortcutPlatform")
                Toggle("Control + Option as Command", isOn: Binding(
                    get: { input.controlOption ?? mac },
                    set: { input.controlOption = $0 }
                )).accessibilityIdentifier("controlOption")
            } header: { Text("Keyboard") } footer: {
                Text("Use Control + Option on a connected keyboard to send Command to the Mac. Try Control + Option + Space for Spotlight. The ⌘ button also opens shortcuts without a hardware keyboard.")
            }
            Section {
                Toggle("Show gesture feedback", isOn: $input.showFeedback)
                Toggle("Show held mouse buttons", isOn: $input.indicators)
                VStack(alignment: .leading) {
                    LabeledContent("Hold to drag", value: "\(Int((input.hold * 1000).rounded())) ms")
                    Slider(value: $input.hold, in: 0.15...1.0, step: 0.05).accessibilityLabel("Hold to drag")
                }
            } header: { Text("Touch") } footer: {
                Text("Tap with two fingers to right-click or three to middle-click. Hold still before moving to drag. Pinch to zoom. In trackpad mode, use two fingers to scroll.")
            }
            Button("Restore Defaults") { reset = true }
                .confirmationDialog("Reset these controls for this computer?", isPresented: $reset, titleVisibility: .visible) {
                    Button("Restore Defaults") { input = RemoteControls() }
                }
        }
        .scrollContentBackground(.hidden).background { OrbitBackdrop(quiet: true) }
        .navigationTitle("Gestures & Keyboard").navigationBarTitleDisplayMode(.inline)
    }

    private func mapping(_ gesture: RemoteInputGesture) -> some View {
        Picker(selection: Binding(get: { input.action(for: gesture, mac: mac) }, set: { value in
            input.assign(value, to: gesture)
            if gesture != .pencilDoubleTap && gesture != .pencilSqueeze { practice = gesture }
        })) {
            ForEach(ControlAction.allCases.filter {
                (!$0.macOnly || mac) && ($0 != .secondary || gesture == .pencilDoubleTap)
            }) { item in
                Text(item.title).tag(item)
            }
        } label: {
            Label(gesture.title, systemImage: gesture.icon)
        }.accessibilityIdentifier("binding." + gesture.rawValue)
    }
}

private struct GestureRehearsal: View {
    let input: RemoteControls
    let mac: Bool
    @Binding var direction: RemoteInputGesture
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var cycle = 0
    private var action: ControlAction { input.action(for: direction, mac: mac) }

    var body: some View {
        let offset = reduced ? CGSize.zero : vector
        VStack(spacing: 12) {
            HStack(spacing: 17) {
                ZStack {
                    Circle().fill(.white.opacity(0.13))
                    HStack(spacing: 4) {
                        ForEach(0..<3, id: \.self) { _ in
                            Capsule().fill(.white.gradient).frame(width: 10, height: 20)
                        }
                    }
                    .keyframeAnimator(initialValue: CGFloat.zero, trigger: cycle) { content, position in
                        content.offset(x: offset.width * position, y: offset.height * position)
                    } keyframes: { _ in
                        CubicKeyframe(-0.55, duration: 0.08)
                        CubicKeyframe(1, duration: 0.22)
                        SpringKeyframe(0, duration: 0.4)
                    }
                }.frame(width: 72,height: 72).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(direction.title).font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.75))
                    Text(action.title).font(.title3.bold()).lineLimit(2).minimumScaleFactor(0.74)
                        .accessibilityIdentifier("practiceResult")
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 4).contentShape(Rectangle())
            .overlay {
                PracticeInput { direction in choose(direction) }.accessibilityHidden(true)
            }
            HStack(spacing: 7) {
                ForEach([RemoteInputGesture.swipeLeft, .swipeUp, .swipeDown, .swipeRight], id: \.self) { item in
                    Button { choose(item) } label: {
                        Image(systemName: item.icon).font(.body.bold())
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(.white.opacity(item == direction ? 0.29 : 0.10), in: Capsule())
                    }.buttonStyle(.plain).accessibilityLabel("Preview " + item.title)
                        .accessibilityIdentifier("practice." + item.rawValue)
                }
            }
        }
        .padding(15).foregroundStyle(.white)
        .background(LinearGradient(colors: [Color(red:0.07,green:0.23,blue:0.46), Color(red:0.15,green:0.32,blue:0.81),
                                           Color(red:0.36,green:0.24,blue:0.76)], startPoint:.topLeading,endPoint:.bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 23))
        .sensoryFeedback(.selection, trigger: cycle)
        .onAppear { cycle += 1 }
    }

    private var vector: CGSize {
        switch direction {
        case .swipeLeft: CGSize(width: -14,height: 0)
        case .swipeRight: CGSize(width: 14,height: 0)
        case .swipeUp: CGSize(width: 0,height: -15)
        case .swipeDown: CGSize(width: 0,height: 15)
        default: .zero
        }
    }

    private func choose(_ value: RemoteInputGesture) {
        direction = value
        cycle += 1
    }
}

/// No remote session is available to the practice view.
struct PracticeInput: UIViewRepresentable {
    let choose: (RemoteInputGesture) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(choose: choose) }
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        for count in [1,3] {
            let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
            pan.minimumNumberOfTouches = count
            pan.maximumNumberOfTouches = count
            view.addGestureRecognizer(pan)
        }
        return view
    }
    func updateUIView(_ uiView: UIView, context: Context) { context.coordinator.choose = choose }
    @MainActor final class Coordinator: NSObject {
        var choose: (RemoteInputGesture) -> Void
        var tracker = RemoteSwipeRecognizer()
        init(choose: @escaping (RemoteInputGesture) -> Void) { self.choose = choose }
        @objc func pan(_ pan: UIPanGestureRecognizer) {
            if pan.state == .began { tracker.reset() }
            guard pan.state == .began || pan.state == .changed || pan.state == .ended else { return }
            if let gesture = tracker.sample(translation: pan.translation(in: pan.view),
                                             endingVelocity: pan.state == .ended ? pan.velocity(in: pan.view) : nil) {
                choose(gesture)
            }
        }
    }
}

struct TrackpadSurface: View {
    let name: String
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red:0.07,green:0.11,blue:0.20), Color(red:0.04,green:0.05,blue:0.09)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Canvas { context, size in
                for x in stride(from: 8.0, to: size.width, by: 19) {
                    for y in stride(from: 8.0, to: size.height, by: 19) {
                        context.fill(Path(ellipseIn: CGRect(x:x, y:y, width:1.55,height:1.55)), with: .color(.white.opacity(0.11)))
                    }
                }
            }
            GeometryReader { proxy in
                if proxy.size.height > 440 {
                    VStack(spacing: 12) {
                        Image(systemName: "hand.point.up.left.fill").font(.system(size: 33)).foregroundStyle(.cyan)
                        Text(name).font(.title2.bold()).lineLimit(1)
                        Text("Move with one finger. Scroll or right-click with two.")
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }.padding(.horizontal, 24).frame(maxWidth: 340).foregroundStyle(.white)
                        .position(x: proxy.size.width/2, y: max(155,proxy.size.height * 0.34))
                } else if proxy.size.height > 280 {
                    Label(name, systemImage: "hand.point.up.left.fill").font(.headline).lineLimit(1)
                        .position(x: proxy.size.width/2, y: 110)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct AppSwitcherOverlay: View {
    let keys: RemoteKeys
    @State private var step = 0

    var body: some View {
        ZStack {
            Color.clear.contentShape(Rectangle())
                .onTapGesture { keys.finish() }
                .gesture(DragGesture(minimumDistance: 15).onEnded { drag in
                    let movement = drag.translation
                    if abs(movement.width) > 32 && abs(movement.width) > abs(movement.height) {
                        advance(back: movement.width > 0)
                    } else if movement.height > 50 { keys.finish(cancel: true) }
                })
            VStack {
                Spacer()
                Text("App Switcher").font(.subheadline.bold()).foregroundStyle(.white)
                    .padding(.horizontal, 15).padding(.vertical, 8).orbitGlass(Capsule())
                HStack(spacing: 8) {
                    Button { keys.finish(cancel: true) } label: {
                        Image(systemName: "xmark").frame(width: 45, height: 46).contentShape(Rectangle())
                    }.accessibilityLabel("Cancel switch").accessibilityIdentifier("switchCancel")
                    Divider().frame(height: 23)
                    Button { advance(back: true) } label: {
                        Image(systemName: "chevron.left").frame(width: 46, height: 46).contentShape(Rectangle())
                    }.accessibilityLabel("Previous app").accessibilityIdentifier("switchBack")
                    Button { advance(back: false) } label: {
                        Image(systemName: "chevron.right").frame(width: 46, height: 46).contentShape(Rectangle())
                    }.accessibilityLabel("Next app").accessibilityIdentifier("switchNext")
                    Button { keys.finish() } label: {
                        Text("Open").font(.body.bold()).frame(width: 82, height: 44).contentShape(Rectangle())
                    }
                        .background(.blue.gradient, in: Capsule()).accessibilityIdentifier("switchConfirm")
                }
                .font(.headline).buttonStyle(.plain).foregroundStyle(.white)
                .padding(6).orbitGlass(Capsule())
                .padding(.bottom, 43)
            }
        }
        .sensoryFeedback(.selection, trigger: step)
        .accessibilityAction(.escape) { keys.finish(cancel: true) }
    }

    private func advance(back: Bool) { keys.step(back: back); step += 1 }
}

struct SessionPicker: View {
    let model: Session
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                if model.openSessions().isEmpty {
                    ContentUnavailableView("No other sessions", systemImage: "rectangle.on.rectangle",
                        description: Text("Minimize a session to keep it available while you open another device."))
                } else {
                    ForEach(model.openSessions()) { target in
                        Button {
                            model.switchSession(to: target.id)
                        } label: {
                            HStack(spacing: 12) {
                                DeviceIcon(model: target.mac.hardware, wallpaper: target.mac.cover).frame(width: 78, height: 54)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(target.mac.name).font(.headline)
                                    Label(target.service.rawValue + " · " + (target.route?.rawValue ?? ""), systemImage: target.service.symbol)
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: target.requiresUnlock ? "lock.fill" : "arrow.up.right")
                                    .foregroundStyle(.secondary)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("toSession." + target.service.rawValue)
                    }
                }
            }
            .scrollContentBackground(.hidden).background { OrbitBackdrop(quiet: true) }
            .navigationTitle("Switch Sessions").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }.presentationDetents([.medium,.large]).presentationDragIndicator(.visible)
    }
}
