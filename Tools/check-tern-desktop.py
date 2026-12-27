"""Test desktop handoff with a temporary Tern window and isolated tmux server."""
import json
import os
import shutil
import shlex
import signal
import subprocess
import tempfile
import time
import uuid
from pathlib import Path

base = Path(__file__).resolve().parent.parent
source = base / "Packages/HarborBridge/Sources/HarborBridge/Launch.swift"
tern = Path("/Applications/Tern.app/Contents/MacOS/tern")
tmux = shutil.which("tmux")
if not tern.is_file() or not tmux:
    raise SystemExit("The local check needs Tern in Applications and tmux on PATH.")

with tempfile.TemporaryDirectory(prefix="orb-", dir="/tmp") as folder:
    home = Path(folder)
    conf = home / "config"
    conf.mkdir()
    token = str(uuid.uuid4())
    name = "orbit-" + token
    socket = home / "daemon.sock"
    env = {
        "HOME": folder, "TMUX_TMPDIR": folder, "TERM": "xterm-256color", "SHELL": "/bin/sh",
        "PATH": f"{Path(tmux).parent}:/usr/bin:/bin:/usr/sbin:/sbin",
        "TERN_CONFIG_DIR": str(conf), "TERN_DAEMON_SOCKET": str(socket),
        "LC_ALL": "en_US.UTF-8"
    }
    swift = home / "main.swift"
    swift.write_text('''import Foundation
let workspace = AgentWorkspace(id: UUID(uuidString: CommandLine.arguments[1])!)
let scripts = try [
    WorkspaceCommand.createShell(workspace, directory: "~").script(),
    WorkspaceCommand.inventory.script(),
    WorkspaceCommand.showInTern(workspace).script()
]
FileHandle.standardOutput.write(try JSONEncoder().encode(scripts))
''')
    subprocess.run(["xcrun", "swiftc", str(source), str(source.with_name("DeviceActions.swift")), str(swift), "-o", str(home/"probe")], check=True)
    create, inventory, show = json.loads(subprocess.check_output([home/"probe", token]))
    # Keep the original launch command and isolate its environment.
    insert = show.index(" || exit 75")
    additions = ["-n", "-g"] + [arg for k, v in env.items() for arg in ("--env", f"{k}={v}")] + ["--args", "--dir", folder]
    refocus = show.replace("/usr/bin/open -b so.stencil.tern || exit 75",":")
    show = show[:insert] + " " + shlex.join(additions) + show[insert:]

    def run(*args, check=True):
        return subprocess.run(args, env=env, cwd=folder, capture_output=True, text=True,
                              timeout=12, check=check).stdout.strip()

    def mux(*args, **opts):
        return run(tmux, "-u", "-L", "orbit-omp", "-f", "/dev/null", *args, **opts)

    def pid():
        return int(mux("display-message", "-p", "-t", "=" + name + ":", "#{pane_pid}"))

    def own_window_pids():
        rows = subprocess.check_output(["/bin/ps", "-axo", "pid=,command="], text=True)
        for row in rows.splitlines():
            parts = row.strip().split(" ", 1)
            if len(parts) == 2 and parts[1] == str(tern) + " --dir " + folder:
                yield int(parts[0])

    control = None
    try:
        run("/bin/sh", "-c", create)
        before = pid()
        report = run("/bin/sh", "-c", inventory)
        if "live " + name not in report.splitlines():
            raise RuntimeError("Created workspace missing from inventory")
        print("Real shell started and visible to Orbit inventory.", flush=True)
        # Stand in for the phone with a second client that stays connected.
        control = subprocess.Popen(
            [tmux, "-C", "-u", "-L", "orbit-omp", "-f", "/dev/null",
             "attach-session", "-t", "=" + name],
            stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            cwd=folder, env=env)
        deadline = time.monotonic() + 4
        while control.poll() is None and time.monotonic() < deadline:
            initial = mux("list-clients", "-F", "#{client_pid}").splitlines()
            if str(control.pid) in initial:
                break
            time.sleep(0.05)
        else:
            raise RuntimeError("The first tmux client did not connect")
        try:
            run("/bin/sh", "-c", show)
        except subprocess.CalledProcessError as error:
            raise RuntimeError(f"Tern handoff exited with {error.returncode}: {error.stderr.strip()[:200]}") from None
        deadline = time.monotonic() + 12
        while time.monotonic() < deadline:
            clients = mux("list-clients", "-F", "#{client_pid}", check=False).splitlines()
            if str(control.pid) in clients and len(clients) > len(initial) and pid() == before:
                print("Tern joined the same shell and the first client stayed attached.", flush=True)
                break
            time.sleep(0.2)
        else:
            raise RuntimeError("Tern did not attach to the test session.")
        previous = mux("list-clients", "-F", "#{client_pid}")
        try:
            run("/bin/zsh", "-c", refocus)
        except subprocess.CalledProcessError as error:
            raise RuntimeError(f"Tern refocus failed {error.returncode}: {error.stderr[:160]}") from None
        if previous != mux("list-clients", "-F", "#{client_pid}"):
            raise RuntimeError("Repeated handoff created another client.")
        print("A repeated handoff focused the existing attachment.")
    finally:
        mux("kill-session", "-t", "=" + name, check=False)
        if control is not None:
            control.stdin.close()
            try:
                control.wait(timeout=2)
            except subprocess.TimeoutExpired:
                control.terminate()
                control.wait(timeout=2)
        time.sleep(0.6)
        for window_pid in own_window_pids():
            try:
                os.kill(window_pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
        if socket.exists():
            run(str(tern), "daemon", "stop", "--socket", str(socket), check=False)
