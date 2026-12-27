#!/usr/bin/env python3
"""Recreate Orbit's pinned VNC source package without overwriting local edits."""

import argparse
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = ROOT / "Packages" / "rootshell-vnc"
ORIGIN = "https://github.com/kitknox/rootshell-vnc.git"
PARTS = ("Package.swift", "Sources", "Tests")


def fingerprint(root):
    digest = hashlib.sha256()
    for part in PARTS:
        entry = root / part
        if not entry.exists() or entry.is_symlink():
            raise SystemExit(f"Missing or invalid VNC source {part}")
        for file in sorted(entry.rglob("*")) if entry.is_dir() else [entry]:
            if file.is_symlink():
                raise SystemExit("Unexpected symlink in VNC sources")
            if file.is_file() and file.name != ".DS_Store":
                digest.update(file.relative_to(root).as_posix().encode() + b"\0")
                digest.update(hashlib.sha256(file.read_bytes()).digest())
    return digest.hexdigest()


def verify(root):
    if fingerprint(root) != (PACKAGE / "SOURCE.sha256").read_text().strip():
        raise SystemExit("VNC source differs from the pinned checkout. Preserve local edits before restoring.")


def restore(path, revision):
    def git(*args):
        subprocess.run(["git", *args], cwd=path, check=True,
                       env={**{k: v for k, v in os.environ.items() if k not in
                               {"GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE"}},
                            "GIT_TERMINAL_PROMPT": "0"})

    git("init", "--quiet")
    git("fetch", "--quiet", "--no-tags", "--depth=1", ORIGIN, revision)
    git("checkout", revision, "--", *PARTS, "LICENSE")
    if (path / "LICENSE").read_bytes() != (PACKAGE / "LICENSE").read_bytes():
        raise SystemExit("The upstream license differs from the reviewed license")
    git("apply", "--whitespace=error", str(PACKAGE / "Orbit.patch"))
    verify(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Verify the installed sources offline")
    args = parser.parse_args()
    if args.check or any((PACKAGE / part).exists() for part in PARTS):
        verify(PACKAGE)
        return
    revision = (PACKAGE / "UPSTREAM").read_text().strip()
    if not re.fullmatch("[0-9a-f]{40}", revision):
        raise SystemExit("Expected an exact upstream Git revision")
    build = ROOT / ".build"
    build.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=build) as directory:
        staging = Path(directory)
        restore(staging, revision)
        for name in PARTS:
            if os.path.lexists(PACKAGE / name):
                raise SystemExit("VNC destination already exists")
            shutil.move(staging / name, PACKAGE / name)
    print("Verified and installed the VNC package")


if __name__ == "__main__":
    main()
