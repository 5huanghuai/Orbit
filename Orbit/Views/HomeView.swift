import SwiftUI
import CoreSpotlight
import LocalAuthentication

struct HomeView: View {
    let library: Library
    @Environment(\.scenePhase) var scene
    @Environment(\.accessibilityReduceMotion) var reduced
    @Namespace var tileMotion
    @Namespace var folderMotion
    @State var openFolderID: UUID?
    @State var removingFolder: DeviceFolder?
    var openFolder: DeviceFolder? { library.folders.first { $0.id == openFolderID } }
    var monitor: Bool {
        checkReachability && !locked && scene == .active && active == nil && panel == nil
    }
    var liveIDs: Set<UUID> { Set(minimized.filter { $0.phase == .connected }.map { $0.mac.id }) }
    func showFolder(_ id: UUID?) {
        withAnimation(reduced ? .easeOut(duration: 0.16) : .spring(duration: 0.39, bounce: 0.15)) {
            openFolderID = id
        }
    }
    func source(for sheet: Panel) -> UUID? {
        guard !reduced, case .details(let mac) = sheet else { return nil }
        return mac.id
    }
    @Environment(\.colorScheme) var libraryAppearance
    @Environment(\.supportsMultipleWindows) var supportsWindows
    @Environment(\.openWindow) var openWindow
    @AppStorage("indexMacs") private var indexing = false
    @AppStorage("lockLibrary") private var lockLibrary = Library.lockByDefault
    @State private var unlocked = false
    @State private var authorizing = false
    @State private var libraryAuth: LAContext?
    @State private var unlockHelp: String?
    @State private var attemptedUnlock = false
    @State var minimized: [Session] = []
    @Environment(\.horizontalSizeClass) var sizeClass
    @Environment(\.verticalSizeClass) var heightClass
    @Environment(\.dynamicTypeSize) var typeSize
    @State var page = LibraryPage.library
    @State var splitVisibility: NavigationSplitViewVisibility = .automatic
    @State var splitWidth: CGFloat = 0
    @State var detailWidth: CGFloat = 0
    @State var afterSheet: Launch?
    @State var nextPanel: Panel?
    @State var tailnetSelection: UUID?
    @AppStorage("showDeviceIcons") var showIcons = true
    @AppStorage("libraryLayout") var layout = GalleryLayout.grid
    @AppStorage("gridSize") var gridSize = 156.0
    @AppStorage("checkReachability") private var checkReachability = true
    @State var adjustingSize = false
    @AppStorage("libraryOrder") var order = GalleryOrder.saved
    @AppStorage("connectionTap") var tap = ConnectionTap.choose
    @State var filter = ""
    @State var pending: QuickConnect?
    @State private var confirm: QuickConnect?
    @State private var inbox = ShortcutInbox.shared
    @Binding var windowRequest: QuickConnect?
    var locked: Bool { lockLibrary && !unlocked }
    var matches: [Mac] {
        let searchFolders = Set(library.folders.filter {
            page == .search && !filter.trim.isEmpty && $0.name.localizedCaseInsensitiveContains(filter.trim)
        }.flatMap(\.members))
        let list = library.macs.filter { mac in
            switch page {
            case .local: !mac.local.isEmpty
            case .tailscale: !mac.tailscale.isEmpty
            case .search: filter.trim.isEmpty || searchFolders.contains(mac.id) || [mac.name, mac.local, mac.tailscale, mac.username].contains {
                $0.localizedCaseInsensitiveContains(filter.trim)
            }
            default: true
            }
        }
        return list.sorted { a, b in
            if (a.pinned == true) != (b.pinned == true) { return a.pinned == true }
            switch order {
            case .saved: return false
            case .name: return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        }
    }
    @State var panel: Panel?
    @State var active: Session?
    @State var scheduled: Launch?
    @State var sessionToResume: UUID?
    @State var deleting: Mac?
    @State var error: String?

    enum Panel: Identifiable {
        case edit(Mac), details(Mac), artwork(Mac), settings, guide, tailnet
        case folder(DeviceFolder, editing: Bool)
        var id: String {
            switch self {
            case .edit(let mac): mac.id.uuidString
            case .details(let mac): "details-" + mac.id.uuidString
            case .artwork(let mac): "art-" + mac.id.uuidString
            case .settings: "settings"
            case .guide: "guide"
            case .tailnet: "tailnet"
            case .folder(let folder, _): "group-" + folder.id.uuidString
            }
        }
    }

    private var protectedContent: some View {
        ZStack {
            content
                .disabled(locked && active == nil)
                .opacity(locked || scene != .active ? 0 : 1)
                .accessibilityHidden((locked && active == nil) || scene != .active)
            if locked && active == nil {
                LockPlate().overlay(alignment: .bottom) {
                    VStack(spacing: 14) {
                        if let unlockHelp {
                            Text(unlockHelp).font(.callout).foregroundStyle(.primary)
                                .multilineTextAlignment(.center).padding(16).orbitPanel()
                                .padding(.horizontal, 30)
                        }
                        Button("Unlock Orbit", action: authorize)
                            .buttonStyle(ActionStyle()).frame(maxWidth: 232).disabled(authorizing)
                    }.padding(.bottom, 36)
                }
            }
        }
        .onChange(of: scene, initial: true) {
            if scene == .background {
                minimized.forEach { $0.requiresUnlock = true }
                if lockLibrary {
                    libraryAuth?.invalidate()
                    libraryAuth = nil
                    authorizing = false
                    unlocked = false
                    attemptedUnlock = false
                    afterSheet = nil
                    nextPanel = nil
                    // Keep the folder presenter mounted until its session closes.
                    if active == nil { openFolderID = nil }
                    removingFolder = nil
                    panel = nil
                    confirm = nil
                    deleting = nil
                }
            }
            processRequests()
        }
        .onChange(of: page) { openFolderID = nil }
        .onChange(of: library.folders) {
            if openFolder == nil { openFolderID = nil }
        }
        .onChange(of: active?.id) {
            if locked && active == nil { openFolderID = nil }
            processRequests()
        }
        .onChange(of: panel?.id) { processRequests() }
        .onChange(of: lockLibrary) { unlocked = scene == .active }
        .task {
            if UserDefaults.standard.bool(forKey: "retrySearchIndex") {
                UserDefaults.standard.removeObject(forKey: "retrySearchIndex")
                ComputerSearch.refresh(library.macs, enabled: indexing)
            }
        }
        .onChange(of: indexing) { ComputerSearch.refresh(library.macs, enabled: indexing) }
        .onChange(of: library.macs) {
            for session in minimized where !library.macs.contains(where: { $0.id == session.mac.id }) {
                session.close()
            }
            minimized.removeAll { session in !library.macs.contains { $0.id == session.mac.id } }
            if let active, !library.macs.contains(where: { $0.id == active.mac.id }) {
                active.close()
                self.active = nil
            }
            if indexing { ComputerSearch.refresh(library.macs, enabled: true) }
            OrbitShortcuts.updateAppShortcutParameters()
        }
    }

    var body: some View {
        protectedContent
        .onChange(of: windowRequest, initial: true) {
            if let windowRequest { pending = windowRequest; self.windowRequest = nil; processRequests() }
        }
        .onChange(of: inbox.pending, initial: true) { processRequests() }
        .onOpenURL { url in
            if let request = QuickConnect(url: url) { pending = request; processRequests() }
        }
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            if let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String, let uuid = UUID(uuidString: id) {
                pending = QuickConnect(.screen, computer: uuid)
                processRequests()
            }
        }
        .alert("Open \(confirm?.mode.label ?? "session")?", isPresented: .init(
            get: { confirm != nil && !locked }, set: { if !$0 { confirm = nil } }
        ), presenting: confirm) { request in
            Button("Connect") {
                if let connection = request.resolve(in: library.macs) { connect(connection) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { request in
            Text(request.resolve(in: library.macs)?.mac.name ?? "Saved Mac")
        }
    }

    private func authorize() {
        guard locked, !authorizing, scene == .active, active == nil else { return }
        attemptedUnlock = true
        authorizing = true
        unlockHelp = nil
        let context = LAContext()
        libraryAuth = context
        Task {
            defer {
                if libraryAuth === context {
                    authorizing = false
                    libraryAuth = nil
                }
            }
            do {
                let approved = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Open your Orbit library")
                guard approved, libraryAuth === context, scene != .background else { return }
                unlocked = true
                processRequests()
            } catch {
                guard libraryAuth === context else { return }
                if (error as? LAError)?.code == .passcodeNotSet {
                    unlockHelp = "Set a device passcode in Settings to unlock Orbit."
                }
            }
        }
    }

    private func processRequests() {
        guard scene == .active, active == nil, panel == nil, afterSheet == nil, scheduled == nil, sessionToResume == nil else { return }
        if locked { if !attemptedUnlock { authorize() }; return }
        if let fromShortcut = inbox.pending { pending = fromShortcut; inbox.pending = nil }
        guard let request = pending else { return }
        pending = nil
        if request.resolve(in: library.macs) != nil { confirm = request }
        else { error = request.computer == nil ? "Open a Mac’s menu and choose Set as favorite to use the widget." : "This Mac is no longer saved." }
    }
}
