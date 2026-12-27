#!/usr/bin/env python3
"""Restore the pinned VNC dependency and render missing device art for Xcode."""

from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def prepare_art():
    catalog = ROOT / "Orbit/Assets.xcassets"
    for drawing in sorted((ROOT / "Art/Illustrations").glob("*.svg")):
        name = drawing.stem
        if name == "OhMyPi":
            output = catalog / "OhMyPi.imageset/OhMyPi.png"
        else:
            output = catalog / f"Hardware-{name}.imageset/Device.png"
        if output.exists():
            continue
        if not (output.parent / "Contents.json").is_file():
            raise SystemExit(f"Missing image set for {name}")
        with tempfile.TemporaryDirectory() as tmp:
            rendered = Path(tmp) / output.name
            subprocess.run(["/usr/bin/sips", "-s", "format", "png", str(drawing),
                            "--out", str(rendered)], check=True, stdout=subprocess.DEVNULL)
            try:
                with output.open("xb") as destination:
                    destination.write(rendered.read_bytes())
            except FileExistsError:
                continue


if __name__ == "__main__":
    subprocess.run([sys.executable, str(ROOT / "Tools/prepare-vnc.py")], check=True)
    prepare_art()
