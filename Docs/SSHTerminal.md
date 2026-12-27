# SSH in Orbit

Tap a computer and choose **SSH**. The connected view uses a compact tab bar and a single terminal pane, inspired by [Stencil's Tern mobile preview](https://stencil.so/tern). Orbit runs the interactive SSH shell through SwiftTerm. Your shell still controls the prompt, output and colours it sends.

<img src="Terminal.png" width="245" alt="Connected SSH session on the Duo cover"> <img src="GraphiteOpen.png" width="490" alt="Connected SSH session on the open display">

## The connected view

- The top row shows the saved computer and the active session. Tap the SSH tab or workspace name to minimize the session, switch to another open connection or change the appearance. Wider windows also show other open sessions as tabs.
- The highlighted label shows the current directory when the shell reports one. A shell that doesn't report it shows your account or the workspace's starting directory. Orbit displays the path locally and never uses it to run a command, open a file or choose a connection.
- The connection route and, on wide displays, the live terminal dimensions appear on the right. Tap **Set up key** to enrol an SSH key. The same action is available from **… → Set up SSH key**.
- Tap the folder button to open the computer's file browser. On a narrow screen choose **… → Browse Files**. The shell stays in Sessions.
- Tap the magnifying glass to find previous output. Use the arrows to move between matches. Close search with **×**. Text entered in the search field stays on the phone.

![Find previous output](GraphiteFind.png)

## Keyboard and appearance

Tap the terminal or the keyboard button to type. The shortcuts beneath the pane work with the keyboard hidden. Swipe sideways along them to reach more keys. **ctrl** and **⌥** open the [system keyboard](Keyboard.md) with a modifier selected for the next key.

Graphite and 14-point type are the defaults for new preferences. Orbit preserves existing choices. Change them from **… → Appearance** or **Settings → Terminal appearance** without reconnecting.

<img src="SSHKeyboard.png" width="238" alt="The iPhone keyboard with an active SSH terminal"> <img src="GraphiteWorkspace.png" width="493" alt="A connected workspace using the same terminal layout">

These screenshots use a local test server.
