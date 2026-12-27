import SwiftUI
import LocalAuthentication
import NIOSSH

struct KeyView: View {
    var session: Session? = nil
    @State private var publicKey = ""
    @State private var key: NIOSSHPrivateKey?
    @State private var copied = false
    @State private var error: String?
    @State private var verifier = DeviceKeyVerifier()
    @State private var generating = false
    @Environment(\.scenePhase) private var scene

    var body: some View {
        Form {
            Section {
                Text("Orbit generates an Ed25519 key on this device. The private key stays in the passcode-protected Keychain and requires device authentication.")
                if publicKey.isEmpty {
                    Button("Create or unlock device key", systemImage: "key.fill") {
                        generating = true
                        Task {
                            defer { generating = false }
                            do {
                                let unlocked = try await Vault.deviceKey(context: LAContext())
                                guard scene != .background else { return }
                                key = unlocked
                                publicKey = String(openSSHPublicKey: unlocked.publicKey) + " orbit"
                            } catch is CancellationError { }
                            catch { self.error = error.localizedDescription }
                        }
                    }.disabled(generating).accessibilityIdentifier("createSSHKey")
                } else {
                    Text(publicKey).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                    Button(copied ? "Public key copied" : "Copy public key", systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = publicKey
                        copied = true
                    }.accessibilityIdentifier("copySSHKey")
                }
            } header: { Text("1. Get your public key") }
            Section {
                Text("In Terminal on the host, sign in as the same user. Create the SSH folder and open its authorized keys file.")
                Text("mkdir -p ~/.ssh && chmod 700 ~/.ssh\nnano ~/.ssh/authorized_keys")
                    .font(.footnote.monospaced()).textSelection(.enabled)
                Text("Paste the entire public key on its own new line. Preserve the other keys. Save with Control-O and Return, then exit with Control-X.")
                Text("chmod 600 ~/.ssh/authorized_keys").font(.footnote.monospaced()).textSelection(.enabled)
                Text("You can also do this in your current Orbit SSH session using Paste in Terminal options.")
            } header: { Text("2. Add the key on the host") }
            Section {
                if let session, let route = session.route {
                    if session.keyEnabled {
                        Label("Verified. New connections will use this device key.", systemImage: "checkmark.circle.fill")
                    } else {
                        Text("Test as \(session.username) on \(session.mac.name) using \(route.rawValue). Your current session stays connected.")
                        Button(verifier.busy ? "Testing key…" : "Test key and enable") {
                            guard let key, session.phase == .connected else { return }
                            verifier.verify(mac: session.mac, route: route, username: session.username, key: key) {
                                try session.enableVerifiedKey(key)
                            }
                        }.disabled(key == nil || verifier.busy)
                            .accessibilityIdentifier("verifySSHKey")
                        if let issue = verifier.issue { Text(issue).foregroundStyle(.orange) }
                    }
                } else {
                    Text("Open a password SSH session and choose Set up SSH key from Terminal options. Test key and enable switches the profile only after a successful login.")
                }
            } header: { Text("3. Verify before switching") }
        }
        .navigationTitle("SSH device key").navigationBarTitleDisplayMode(.inline)
        .problem($error)
        .onDisappear { verifier.cancel(); key = nil }
        .onChange(of: scene) {
            if scene == .background { verifier.cancel(); key = nil; publicKey = "" }
        }
    }
}
