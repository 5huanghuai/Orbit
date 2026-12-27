"""Optional macOS smoke check. No project, account, agent prompt or Tern window is used."""
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parent.parent
sources = root / "Packages/HarborBridge/Sources/HarborBridge"
tern = shutil.which("tern")
if not tern:
    raise SystemExit("Tern must be installed to check the Tern CLI.")
normal = shutil.which("omp")
if not normal:
    raise SystemExit("OMP must be installed to check the OMP CLI.")
tools = [Path(normal)]
managed = Path.home() / "Library/Application Support/Tern/omp/bin/omp"
if managed.is_file() and not managed.samefile(normal):
    tools.append(managed)

with tempfile.TemporaryDirectory(prefix="orbit-cli-") as folder:
    scratch = Path(folder)
    checker = scratch / "main.swift"
    checker.write_text('''import Foundation
let catalog = FileHandle.standardInput.readDataToEndOfFile()
let models = try OmpModel.parse(catalog)
print("catalog decoded, \\(models.count) chat model(s) in isolated home")
''')
    binary = scratch / "check"
    subprocess.run(["xcrun", "swiftc", "-swift-version", "6", str(sources / "Launch.swift"),
                    str(sources / "DeviceActions.swift"), str(sources / "OmpModel.swift"), str(checker), "-o", str(binary)], check=True)
    for executable in tools:
        env = {"PATH": f"{executable.parent}:/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin",
               "HOME": folder, "TMPDIR": folder, "NO_COLOR": "1", "TERM": "xterm-256color"}
        def command(*args):
            return subprocess.check_output(args, env=env, cwd=folder, stdin=subprocess.DEVNULL, timeout=60)
        version = command(str(executable), "--version").strip()
        if version != command(tern, "plain", "omp", "--version").strip():
            raise SystemExit("Unexpected OMP resolution")
        help_text = command(str(executable), "--help")
        for flag in [b"--model", b"--resume", b"--continue", b"--prewalk", b"--prewalk-into"]:
            if flag not in help_text:
                raise SystemExit(f"Missing flag {flag.decode()}")
        print(version.decode(), "direct and Tern plain match", flush=True)
        for prefix in [(str(executable),), (tern, "plain", "omp")]:
            data = command(*prefix, "models", "--json", "--no-extensions")
            subprocess.run([binary], input=data, check=True)
    print(command(tern, "--version").decode().strip())
