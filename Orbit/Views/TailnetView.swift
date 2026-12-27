import SwiftUI
import LocalAuthentication

struct TailnetView: View {
    let library: Library
    var pickingAddress = false
    let choose: (Mac) -> Void
    private var directory: TailnetDirectory { library.tailnet }
    @State private var query = ""
    @State private var account = false
    @State private var session: Session?
    @State private var started = false
    @State private var busy = false
    @State private var issue: String?
    @State private var forget = false
    @State private var selected = Set<String>()
    @State private var selecting = false
    @State private var confirmImport = false
    @State private var refreshTask: Task<Void, Never>?
    @State private var auth = LAContext()
    @Environment(\.scenePhase) private var phase

    private var source: Mac? { library.macs.first { $0.id == directory.source } }
    private var matches: [TailnetDevice] {
        directory.devices.filter { device in
            query.isEmpty || [device.name,device.dns,device.system].contains { $0.localizedStandardContains(query) }
                || device.addresses.contains { $0.contains(query) }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading,spacing: 20) {
                if !directory.configured { setup }
                else {
                    sourceCard
                    if !directory.devices.isEmpty { search }
                    let new = matches.filter { $0.existing(in: library.macs) == nil }
                    let known = matches.filter { $0.existing(in: library.macs) != nil }
                    if new.isEmpty && known.isEmpty {
                        if !query.isEmpty { ContentUnavailableView.search(text: query) }
                        else { ContentUnavailableView("No Devices", systemImage: "network", description: Text("Refresh or change the directory source.")) }
                    }
                    group("New devices", entries: new, saved: false)
                    group("Already added", entries: known, saved: true)
                }
            }
            .frame(maxWidth: 660).padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 36)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            if selecting {
                Button("Add Selected (\(selected.count))") { confirmImport = true }
                    .buttonStyle(ActionStyle()).disabled(selected.isEmpty)
                    .frame(maxWidth: 390).padding(.horizontal, 20).padding(.bottom, 8)
            }
        }
        .background { OrbitBackdrop(quiet: true) }
        .navigationTitle("Tailscale").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if directory.configured {
                    Menu {
                        if !pickingAddress {
                            Button(selecting ? "Cancel selection" : "Select Devices", systemImage: "checkmark.circle") {
                                selected.removeAll()
                                selecting.toggle()
                            }
                        }
                        Menu("Change source", systemImage: "arrow.triangle.branch") { sources }
                        Button("Disconnect Directory", systemImage: "minus.circle", role: .destructive) { forget = true }
                    } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel("Directory options").disabled(busy)
                }
            }
        }
        .sheet(isPresented: $account) {
            AccountSetup(directory: directory).privateWhileInactive()
        }
        .fullScreenCover(item: $session) { model in
            SessionView(model: model) { session = nil }
        }
        .alert("Disconnect directory?", isPresented: $forget) {
            Button("Disconnect", role: .destructive) {
                do { try directory.forget(); selected.removeAll(); selecting = false }
                catch { issue = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Remove the local device list and stored API credential. Your saved connections stay in Orbit.") }
        .alert("Add \(selected.count) devices?", isPresented: $confirmImport) {
            Button("Add Devices", action: addSelected)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Each new connection will use its Tailscale IP and prompt for its own SSH login. Linux devices start with SSH and Files. Use Device Tools to set up screen sharing.")
        }
        .problem($issue)
        .onAppear {
            if !started {
                started = true
                if directory.configured { refresh() }
            }
        }
        .onChange(of: phase) {
            if phase == .background { auth.invalidate(); refreshTask?.cancel() }
        }
        .onDisappear { refreshTask?.cancel() }
    }

    private var setup: some View {
        VStack(spacing: 17) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .font(.system(size: 38, weight: .medium)).frame(width: 86, height: 86)
                .foregroundStyle(Color.action).orbitGlass(Circle()).padding(.top, 14)
            Text("Your Tailscale devices").font(.title2.bold()).multilineTextAlignment(.center)
            Text("Choose a saved computer running Tailscale to read its device list over SSH, or connect a read-only Tailscale account.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 390)
            if !library.macs.isEmpty {
                VStack(spacing: 0) {
                    ForEach(library.macs) { mac in
                        Button { read(mac) } label: {
                            HStack(spacing: 11) {
                                DeviceIcon(model: mac.hardware, wallpaper: mac.cover).frame(width: 68,height: 48)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(mac.name).foregroundStyle(.primary).font(.headline).lineLimit(1)
                                    Text("Read via SSH").foregroundStyle(.secondary).font(.caption)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
                            }.padding(13).contentShape(Rectangle())
                        }.buttonStyle(OrbitPress()).accessibilityIdentifier("directory." + mac.name)
                        if mac.id != library.macs.last?.id { Divider().padding(.leading, 88) }
                    }
                }.orbitPanel(24)
            }
            Button("Connect Tailscale Account", systemImage: "lock.shield") { account = true }
                .buttonStyle(ActionStyle(primary: library.macs.isEmpty))
                .accessibilityIdentifier("tailnetAccount")
            Text("The list refreshes each time you open Tailscale. Orbit stores the last successful list on this iPhone and only adds devices you choose.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity)
    }

    @ViewBuilder private var sources: some View {
        ForEach(library.macs) { mac in Button(mac.name) { read(mac) } }
        Button("Tailscale API") { account = true }
    }

    private var sourceCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "point.3.connected.trianglepath.dotted").font(.title2).foregroundStyle(.white)
                .frame(width: 46, height: 46).background(Color.indigo.gradient, in: RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading,spacing: 3) {
                Text("\(directory.devices.count) devices").font(.headline)
                Text(source?.name ?? (directory.account ? "Tailscale API" : "Source unavailable"))
                    .font(.subheadline).lineLimit(1)
                if let date = directory.date {
                    Text(date, format: .dateTime.month(.abbreviated).day().hour().minute())
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if busy { ProgressView() }
            else {
                Button(action: refresh) { Image(systemName: "arrow.clockwise").frame(width: 44,height: 44).orbitGlass(Circle(),interactive: true) }
                    .accessibilityLabel("Refresh Tailscale").accessibilityIdentifier("refreshTailnet")
                    .disabled(selecting)
            }
        }.padding(15).orbitPanel(23)
    }

    private var search: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Name, IP or operating system", text: $query)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.accessibilityLabel("Clear search") }
        }.padding(.horizontal, 14).frame(minHeight: 45).background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private func group(_ title: String, entries: [TailnetDevice], saved: Bool) -> some View {
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    if !saved && !pickingAddress {
                        Button(selecting ? "Cancel" : "Select") { selecting.toggle(); selected.removeAll() }
                            .font(.subheadline.weight(.semibold))
                    }
                }.padding(.horizontal, 3)
                ForEach(entries) { peer in
                    Button {
                        if selecting {
                            if selected.contains(peer.id) { selected.remove(peer.id) }
                            else { selected.insert(peer.id) }
                        } else if !pickingAddress, let existing = peer.existing(in: library.macs) {
                            choose(existing)
                        } else { choose(peer.suggested) }
                    } label: {
                        HStack(spacing: 13) {
                            Group {
                                if peer.mobile {
                                    Image(systemName: peer.system == "tvOS" ? "appletv" : "iphone").font(.largeTitle)
                                } else { DeviceIcon(model: peer.hardware, wallpaper: .pacific) }
                            }.frame(width: 67,height: 49)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(peer.name).font(.headline).lineLimit(1)
                                Text(peer.address).font(.subheadline.monospacedDigit()).lineLimit(1).truncationMode(.middle)
                                HStack(spacing: 5) {
                                    if let online = peer.online {
                                        Circle().fill(online ? .green : .gray).frame(width: 7,height: 7)
                                        Text(online ? "Online" : "Offline")
                                    }
                                    Text(peer.hardware.isSpark ? peer.hardware.title : peer.system)
                                    if !peer.available { Text("Unavailable") }
                                }.font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: saved ? "chevron.right" : selecting ? (selected.contains(peer.id) ? "checkmark.circle.fill" : "circle") : "plus.circle.fill")
                                .font(saved ? .subheadline : .title2).foregroundStyle(Color.action)
                        }.padding(13).orbitPanel(21).contentShape(Rectangle())
                    }.buttonStyle(OrbitPress()).disabled(!peer.available || (saved && selecting) || busy)
                        .accessibilityIdentifier("peer." + peer.name)
                }
            }
        }
    }

    private func addSelected() {
        do {
            for peer in directory.devices where selected.contains(peer.id) && peer.available && peer.existing(in: library.macs) == nil {
                try library.save(peer.suggested)
            }
            selecting = false
            selected.removeAll()
        } catch { issue = error.localizedDescription }
    }

    private func read(_ mac: Mac) {
        guard session == nil, !busy else { return }
        selected.removeAll()
        selecting = false
        let model = Session(Launch(mac: mac, service: .tools))
        model.directoryResponse = { [directory] devices in try directory.replace(devices, source: mac.id) }
        session = model
    }

    private func refresh() {
        if let source { read(source); return }
        guard directory.account, !busy else { issue = TailnetError.noAccount.localizedDescription; return }
        busy = true
        let context = LAContext()
        auth = context
        refreshTask = Task {
            defer { busy = false }
            do {
                guard let data = try await Vault.secret(TailnetAccess.account, context: context, reason: "Refresh Tailscale devices")
                else { throw TailnetError.noAccount }
                let access = try JSONDecoder().decode(TailnetAccess.self, from: data)
                let devices = try await access.fetch()
                try Task.checkCancellation()
                try directory.replace(devices, source: nil)
            } catch is CancellationError { }
            catch { issue = error.localizedDescription }
        }
    }
}

private struct AccountSetup: View {
    let directory: TailnetDirectory
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @State private var client = ""
    @State private var secret = ""
    @State private var error: String?
    @State private var loading = false
    @State private var request: Task<Void,Never>?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Create an OAuth client in Tailscale. Give it only Devices Core read access, then enter its ID and secret here.")
                    Link("Open Tailscale credentials", destination: URL(string: "https://login.tailscale.com/admin/settings/trust-credentials")!)
                    Text("Scope   devices:core:read").font(.footnote.monospaced()).textSelection(.enabled)
                }
                Section {
                    TextField("Client ID", text: $client)
                    SecureField("Client secret", text: $secret)
                } footer: { Text("Orbit stores the client in this device’s protected Keychain. Access tokens are temporary. Connecting to a computer still requires Tailscale and the computer’s own login.") }
                Button { connect() } label: {
                    if loading { ProgressView() } else { Text("Connect Account") }
                }.disabled(loading || secret.trim.isEmpty || client.trim.isEmpty)
            }.textInputAutocapitalization(.never).autocorrectionDisabled()
                .navigationTitle("Read-only access").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                .problem($error)
        }
        .onDisappear { request?.cancel(); secret = "" }
        .onChange(of: scene) { if scene == .background { request?.cancel(); secret = "" } }
    }

    private func connect() {
        loading = true
        let access = TailnetAccess(client: client.trim, secret: secret.trim)
        request = Task {
            defer { loading = false }
            do {
                let devices = try await access.fetch()
                try Task.checkCancellation()
                try Vault.saveSecret(JSONEncoder().encode(access), to: TailnetAccess.account)
                try directory.replace(devices, source: nil)
                secret = ""
                dismiss()
            } catch is CancellationError { }
            catch { self.error = error.localizedDescription }
        }
    }
}
