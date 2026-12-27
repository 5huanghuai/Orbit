# HarborBridge

A standalone Swift 6 package for macOS 15 and iOS 18. The Orbit iOS target links this package for OMP and Tern workspace commands. It does not initiate connections, install software, store logins, send user input or execute commands. It has no third-party dependencies.

## Components

- `ConnectionMachine.swift` models workspace connection transitions and retry timing.
- `Launch.swift` builds launch, attachment and installation plans for the remote host.
- `OmpModel.swift` reads the model catalog and filters unusable entries.
- `DeviceActions.swift` defines the supported desktop operations.

## Integration contract

Build a plan only for a user-requested action on a verified Mac. The command strings target a POSIX-compatible shell. The target Mac needs the selected tool on its PATH or in a supported fallback directory. A plain Tern launch runs the ordinary terminal UI. A desktop Tern launch requires a graphical Mac login and cannot be placed inside an Orbit tmux workspace.

```swift
import HarborBridge

let launch = try AgentLaunch(
    surface: .terminal,
    directory: "~/Projects/Example",
    model: "provider/model",
    resume: .useHostDefault
)
let workspace = AgentWorkspace()
let firstStart = try workspace.create(launch)
let reattach = workspace.attach
```

Save the UUID with the Mac before attempting creation. Use `firstStart` once on a dedicated SSH exec channel. After success, use `reattach` on an interactive PTY. A failed attach does not launch a new agent. Keep saved OMP conversation resume separate from tmux reconnection. Orbit's existing session controller owns network retries and authentication. The package tests the connection state machine separately.

The install command builder returns a fixed plan for one named tool. Orbit requests confirmation on a verified connection before sending that plan. Vendor script digests must be reviewed and updated when upstream releases change the installer. The syntax tests parse each generated script without launching an installer.

## Reproduce the checks

From the Orbit project root, run the following commands.

```sh
swift test --package-path Packages/HarborBridge
python3 Tools/check-harbor-tools.py
(cd Packages/HarborBridge && xcodebuild -scheme HarborBridge -configuration Release -destination 'generic/platform=iOS' -derivedDataPath ../../.build/HarborBridge-iOS CODE_SIGNING_ALLOWED=NO build)
Tools/test.sh
```

The Swift tests use local stand-ins for the two executables. On macOS, the workspace tests use temporary tmux servers if installed. The optional Python check calls the installed OMP and Tern CLIs for versions, model metadata and help in an isolated home. It does not issue a prompt. The last command runs the separate Orbit simulator suite.

For an actual local desktop handoff, run `python3 Tools/check-tern-desktop.py` from the project root. It opens a temporary Tern window with its own configuration and a disposable tmux shell. The script requires Tern in Applications and an active macOS GUI session.
