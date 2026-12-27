import SwiftUI
import HarborBridge

struct WorkspaceSetup: View {
    var board: Workspaces? = nil
    var host: String = ""
    @State private var pending: WorkspaceTool?
    var body: some View {
        List {
            if let board, let inventory = board.inventory {
                Section {
                    ForEach([WorkspaceTool.tmux, .omp, .tern]) { tool in
                        if inventory.has(tool) {
                            Label("\(tool.title) installed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("\(tool.title) is missing", systemImage: "exclamationmark.circle")
                                if board.busy == .installing(tool) {
                                    ProgressView("Installing…")
                                } else {
                                    Button("Install \(tool.title)") { pending = tool }
                                        .buttonStyle(.bordered).disabled(board.busy != nil)
                                        .accessibilityIdentifier("install.\(tool.id)")
                                }
                            }
                        }
                    }
                    if let message = board.message { Text(message).foregroundStyle(.orange) }
                    Button("Check again", systemImage: "arrow.clockwise") { board.refresh() }
                        .disabled(board.busy != nil)
                } header: { Text(host) } footer: {
                    Text("tmux keeps a session running when you disconnect. Add Oh My Pi to run an agent. After setup, close this sheet and choose New shell or Oh My Pi.")
                }
            }
            if board?.inventory?.isLinux != true {
                Section {
                    Link("Get Stencil Tern for Mac", destination: URL(string: "https://stencil.so/tern")!)
                    Text("Install Tern in Applications. Allow your account in Remote Login and Screen Sharing and sign in to the Mac desktop. Tap Tern in Orbit to bring its window forward.")
                } header: { GroupTitle("Tern on Mac") }
                Section {
                    Link("Get Tern for iPhone and iPad", destination: URL(string: "https://testflight.apple.com/join/YsjtxpR9")!)
                    Text("To use Stencil’s separate mobile client, choose Connect from mobile in Tern’s command palette on your Mac, then scan its code in Tern.")
                } header: { GroupTitle("Stencil’s iOS app") }
            }
            Section {
                if board?.inventory?.isLinux == true {
                    Text("For a manual tmux install, use your distribution’s package manager. Orbit can install a local copy with apt if the required libraries are present.")
                } else {
                    Text("Persistent workspaces require tmux. If you use Homebrew, install it in Terminal.")
                    Text("brew install tmux").font(.body.monospaced()).textSelection(.enabled)
                }
                Text("To start an agent, install and configure Oh My Pi for the same SSH account.")
            } header: { GroupTitle("Workspaces") }
            Section {
                if board?.inventory?.isLinux != true {
                    Text("Open Tern on Mac brings Tern to the front and switches Orbit to Screen Sharing. Inside a workspace, the Mac button opens that same tmux session in Tern.")
                }
                Text("Go back to detach. Type exit in a shell to end it. Reconnecting only attaches to a running workspace. In Screen Sharing, tap the sliders and choose SSH workspaces to switch back.")
            } header: { GroupTitle("Switching devices") }
        }.navigationTitle("Tern setup").navigationBarTitleDisplayMode(.inline)
        .alert(item: $pending) { tool in
            Alert(title: Text("Install \(tool.title) on \(host)?"),
                  message: Text("Orbit will use your SSH account to download and install \(tool.title) from \(tool.source). Keep Orbit open until the installation finishes."),
                  primaryButton: .default(Text("Install")) { board?.install(tool) },
                  secondaryButton: .cancel())
        }
    }
}
