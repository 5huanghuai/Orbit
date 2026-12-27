#!/usr/bin/env python3
"""Check the publishable working tree or the exact staged snapshot locally."""

import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE_TYPES = {".swift", ".c", ".h", ".m", ".mm", ".py", ".sh"}
PRIVATE_DIRS = {".build", ".git", "DerivedData", "xcuserdata", ".swiftpm", "__pycache__"}
PRIVATE_TYPES = {
    ".ipa", ".zip", ".dmg", ".p12", ".pfx", ".p8", ".key", ".pem", ".mobileprovision",
    ".cer", ".crt", ".xcuserstate", ".mov", ".mp4", ".har", ".pcap", ".log", ".sqlite", ".db",
}
PATTERNS = {
    "home directory": r"/(?:Users|home)/(?!demo(?:/|\b))[\w.-]+",
    "personal project path": r"Documents/(?:Projects/)?Personal/",
    "device identifier": r"(?i)\b[\da-f]{8}-[\da-f]{16}\b",
    "signing identity": r"\bDEVELOPMENT_TEAM\s*[:=]\s*[\"']?[A-Z0-9]{10}\b",
    "email address": r"(?i)\b[\w.%+-]+@[\w.-]+\.[a-z]{2,}\b",
    "private key": r"-----BEGIN [A-Z ]*PRIVATE KEY-----",
}


def git(*args, store=None):
    command = ["git", "-c", "core.excludesfile=/dev/null"]
    if store:
        command.extend([f"--git-dir={store}", f"--work-tree={ROOT}"])
    return subprocess.check_output([*command, *args], cwd=ROOT)


def snapshot(destination, staged, scratch):
    repo = subprocess.run(["git", "rev-parse", "--show-toplevel"], cwd=ROOT, capture_output=True)
    store = None
    if repo.returncode:
        if staged:
            raise SystemExit("No Git index exists. Omit --staged to check publishable files.")
        store = scratch / "inventory.git"
        git("init", "--quiet", "--bare", str(store))
    elif Path(os.fsdecode(repo.stdout).strip()).resolve() != ROOT:
        raise SystemExit("Run this check from an independent Orbit checkout.")

    def paths(*args):
        return [os.fsdecode(item) for item in git("ls-files", "-z", *args, store=store).split(b"\0") if item]

    tracked = {}
    for item in paths("--stage"):
        info, name = item.split("\t", 1)
        mode, blob, stage = info.split()
        if stage != "0" or mode not in ("100644", "100755"):
            raise SystemExit(f"Unmerged path, symlink or submodule requires review: {name}")
        tracked[name] = (mode, blob)

    names = set(tracked)
    if not staged:
        names.update(paths("--others", "--exclude-standard"))
    for name in sorted(names):
        source = ROOT / name
        target = destination / name
        if Path(name).is_absolute() or ".." in Path(name).parts:
            raise SystemExit("Invalid repository path")
        if not staged and not source.exists() and not source.is_symlink():
            continue
        target.parent.mkdir(parents=True, exist_ok=True)
        if staged:
            mode, blob = tracked[name]
            target.write_bytes(git("cat-file", "blob", blob))
            target.chmod(int(mode, 8) & 0o777)
        else:
            if source.is_symlink() or not source.is_file() or ROOT not in source.resolve().parents:
                raise SystemExit(f"Non-regular path requires review: {name}")
            shutil.copyfile(source, target)
            target.chmod(source.stat().st_mode & 0o777)


def comment_issues(text, suffix):
    prefix = "#" if suffix in {".py", ".sh"} else "//"
    previous = False
    for number, line in enumerate(text.splitlines(), 1):
        stripped = line.lstrip()
        comment = stripped.startswith(prefix) and not stripped.startswith("#!")
        if comment and previous:
            yield number, "consecutive comment lines"
        if prefix == "//" and "/*" in line:
            yield number, "block comment"
        previous = comment
    if suffix == ".py":
        import ast
        tree = ast.parse(text)
        for node in ast.walk(tree):
            if isinstance(node, ast.Expr) and isinstance(node.value, ast.Constant):
                if isinstance(node.value.value, str) and node.lineno != node.end_lineno:
                    yield node.lineno, "multi-line docstring"


def ignored_paths(root, files):
    store = root.parent / "rules.git"
    git("init", "--quiet", "--bare", str(store))
    names = b"".join(os.fsencode(file.relative_to(root)) + b"\0" for file in files)
    check = subprocess.run(["git", "-c", "core.excludesfile=/dev/null", f"--git-dir={store}",
                            f"--work-tree={root}", "check-ignore", "--no-index", "--stdin", "-z"],
                           cwd=root, input=names, capture_output=True)
    if check.returncode not in (0, 1):
        raise SystemExit("Could not check publishable paths against .gitignore")
    return {os.fsdecode(p) for p in check.stdout.split(b"\0") if p}


def inspect(root):
    errors = []
    sources = []
    files = [p for p in root.rglob("*") if p.is_file()]
    ignored = ignored_paths(root, files)
    for path in files:
        rel = path.relative_to(root)
        name = rel.as_posix()
        for reason, pattern in PATTERNS.items():
            if re.search(pattern, name):
                errors.append(f"Review a possible {reason} in a filename")
        if (name in ignored or PRIVATE_DIRS.intersection(rel.parts) or path.suffix.lower() in PRIVATE_TYPES
                or re.search(r"(?i)(?:^|/)(?:\.env(?:\..*)?|id_rsa|id_ed25519)$", name)
                or any(part.endswith((".xcarchive", ".xcresult", ".dSYM")) for part in rel.parts)
                or name.startswith(("Docs/Harbor", "Packages/rootshell-vnc/Sources/", "Packages/rootshell-vnc/Tests/"))):
            errors.append(f"{name} needs to stay outside the publication set")
        if path.suffix.lower() in {".png", ".jpg"}:
            signature = b"\x89PNG\r\n\x1a\n" if path.suffix.lower() == ".png" else b"\xff\xd8\xff"
            if not path.read_bytes().startswith(signature):
                errors.append(f"{name} has an unexpected image signature")
            continue
        try:
            text = path.read_text()
        except UnicodeError:
            errors.append(f"{name} is an unexpected binary")
            continue
        if text.startswith("version https://git-lfs.github.com/spec/"):
            errors.append(f"{name} requires a separate review of the Git LFS object")
        if path.suffix.lower() == ".json":
            try:
                document = json.loads(text)
            except ValueError:
                errors.append(f"{name} is not valid JSON")
                continue
            if isinstance(document, dict) and {"version", "computers"} <= document.keys():
                errors.append(f"{name} appears to be an exported Orbit library")
        if path.suffix in SOURCE_TYPES:
            count = len(text.splitlines())
            sources.append((count, name))
            if count > 350:
                errors.append(f"{name} needs a responsibility review ({count} lines)")
            for line, message in comment_issues(text, path.suffix):
                errors.append(f"{name}:{line} {message}")
        for reason, pattern in PATTERNS.items():
            for match in re.finditer(pattern, text):
                line = text.count("\n", 0, match.start()) + 1
                errors.append(f"{name}:{line} review possible {reason}")
        if path.suffix == ".md":
            for md, html in re.findall(r'\]\(([^)]+)\)|src="([^"]+)"', text):
                reference = (md or html).split("#")[0]
                if not reference or "://" in reference:
                    continue
                linked = (path.parent / reference).resolve()
                if root not in linked.parents or not linked.exists():
                    errors.append(f"{name} has a missing or external local link")
    if not sources:
        errors.append("No source files in this snapshot")
    else:
        count, name = max(sources)
        print(f"Checked {len(files)} files, {len(sources)} source files. Largest: {name} ({count} lines).")
    return sorted(set(errors))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--staged", action="store_true", help="Read staged blobs instead of working files")
    args = parser.parse_args()
    if not shutil.which("gitleaks"):
        raise SystemExit("Install Gitleaks before running this check.")
    with tempfile.TemporaryDirectory() as folder:
        temp = Path(folder).resolve()
        tree = temp / "Orbit"
        tree.mkdir()
        snapshot(tree, args.staged, temp)
        errors = inspect(tree)
        if not args.staged and (ROOT / "Packages/rootshell-vnc/Package.swift").exists():
            subprocess.run([sys.executable, str(ROOT / "Tools/prepare-vnc.py"), "--check"], check=True)
        result = subprocess.run(["gitleaks", "dir", "--no-banner", "--redact=100",
                                 "--ignore-gitleaks-allow", str(tree)], cwd=temp)
        if result.returncode:
            errors.append("Gitleaks reported a finding or did not finish")
        if errors:
            print("\n".join(errors), file=sys.stderr)
            return 1
    print("Local preflight passed. Inspect images, asset rights and the final diff separately.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
