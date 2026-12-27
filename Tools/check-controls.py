#!/usr/bin/env python3
"""Check the synthetic RFB receipts from the Mac controls and trackpad UI tests."""
import argparse
from collections import defaultdict
from pathlib import Path

def check(log):
    expected = [
        "right", "released",  # one finger on the swipe pad
        "mission", "released", "windows", "released",
        "left", "released", "right", "released", "spotlight", "released",
        "next", "next", "back", "released",  # open, cycle, accept
        "next", "cancel", "released",
    ]
    sessions = defaultdict(list)
    clicks = []
    for line in log.splitlines():
        if line.startswith("Controls "):
            _, stream, key = line.split()
            sessions[stream].append(key)
        if line.startswith("pointer down "):
            _, _, mask, x, y = line.split()
            clicks.append((int(mask), int(x), int(y)))
    if not any(sequence == expected for sequence in sessions.values()):
        raise SystemExit("Missing a Mac shortcut or key release on a single connection.")
    if not any([a[0], b[0], c[0]] == [1, 4, 2] and a[1:] == b[1:] == c[1:]
               for a, b, c in zip(clicks, clicks[1:], clicks[2:])):
        raise SystemExit("Missing primary, secondary and middle clicks at a common cursor position.")
    print("Verified the swipe pad, Mac commands, app switching, modifier release and three mouse buttons.")

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path, help="Fixture log from testMacControlsAndSwitcher and testTrackpadAndMultiTouch")
    check(parser.parse_args().log.read_text())
