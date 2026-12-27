#!/usr/bin/env python3
"""Run Orbit on a genuine iPhone Duo simulator with both starting poses."""
import argparse
import datetime
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent
DUO = "com.apple.CoreSimulator.SimDeviceType.iPhone-Duo"
STEPS = ["cover", "open", "book", "laptop", "refold"]

def simctl(*args):
    return subprocess.check_output(["xcrun", "simctl", *args], text=True).strip()

def choose_device(selected):
    runtimes = json.loads(simctl("list", "runtimes", "-j"))["runtimes"]
    available = [r for r in runtimes if r["isAvailable"]
                 and any(t["identifier"] == DUO for t in r["supportedDeviceTypes"])]
    if not available:
        raise RuntimeError("No installed runtime supports iPhone Duo. Install iOS 27.1 or later in Xcode.")
    devices = json.loads(simctl("list", "devices", "available", "-j"))["devices"]
    for runtime in sorted(available, key=lambda r: tuple(map(int, r["version"].split("."))), reverse=True):
        matched = [d for d in devices.get(runtime["identifier"], [])
                   if d.get("deviceTypeIdentifier") == DUO and
                   (d["udid"] == selected if selected else d["name"] == "Orbit iPhone Duo")]
        if matched:
            return matched[0]["udid"], runtime["name"]
        if not selected:
            return simctl("create", "Orbit iPhone Duo", DUO, runtime["identifier"]), runtime["name"]
    raise RuntimeError("SIMULATOR_ID is not an available iPhone Duo simulator.")

def verify_receipts(log):
    # Each marker comes from the loopback server after an actual UI input.
    expected = ("Screen", "SSH", "Tern", "Workspace")
    receipts = {service: [] for service in expected}
    for line in log.splitlines():
        if line.startswith("Duo terminal "):
            _, _, service, stream, pose, width, height = line.split()
            receipts[service].append(dict(stream=int(stream), pose=pose, cols=int(width), rows=int(height)))
        if line.startswith("Duo screen "):
            _, _, service, stream, pose, clicks = line.split()
            receipts[service].append(dict(stream=int(stream), pose=pose, clicks=int(clicks)))
    for service, events in receipts.items():
        if [event["pose"] for event in events] != STEPS:
            raise RuntimeError(f"{service} did not acknowledge each pose in order: {events}")
        if len({event["stream"] for event in events}) != 1:
            raise RuntimeError(f"{service} reconnected during the hinge sequence")
        if service in ("Screen", "Tern"):
            if any(e["clicks"] < 1 for e in events):
                raise RuntimeError(f"Missing pointer input on the desktop: {events}")
        else:
            if any(e["cols"] <= 0 or e["rows"] <= 0 for e in events):
                raise RuntimeError(f"Invalid {service} grid")
            if events[0]["cols"] == events[1]["cols"] or events[0]["cols"] != events[-1]["cols"]:
                raise RuntimeError(f"{service} did not resize and return to its original columns: {events}")
    if log.count("desktop Tern requested") != 1:
        raise RuntimeError("Expected one Stencil Tern launch across all poses")
    if "desktop Tern handoff requested" not in log:
        raise RuntimeError("Missing Tern desktop handoff")
    return receipts

def run_suite(device, runtime, pose, root, smoke):
    suite = root / pose
    suite.mkdir()
    bundle = suite / "Orbit.xcresult"
    args = ["Tools/test.sh", "-resultBundlePath", str(bundle)]
    if smoke:
        args.extend("-only-testing:OrbitUITests/OrbitUITests/" + test for test in
                    ["testResizeWhileConnected", "testStencilTernOpensOnMac", "testTernWorkspacesAndScreenHandoff"])
    env = dict(os.environ, SIMULATOR_ID=device, ORBIT_DUO_POSE=pose)
    print(f"Testing {runtime} / {pose} on {device}. Results in {suite}", flush=True)
    with (suite / "xcodebuild.log").open("w") as log:
        run = subprocess.run(args, env=env, stdout=log, stderr=subprocess.STDOUT)
    evidence = ROOT / ".build" / ("open-fixture.log" if pose == "open" else "fixture.log")
    if evidence.exists():
        shutil.copy2(evidence, suite / "fixture.log")
    if run.returncode:
        raise RuntimeError(f"XCTest failed. See {suite / 'xcodebuild.log'}")
    summary = json.loads(subprocess.check_output(
        ["xcrun", "xcresulttool", "get", "test-results", "summary", "--path", str(bundle)]))
    if (summary["result"] != "Passed" or summary["failedTests"] or summary["skippedTests"]
            or not summary["passedTests"] or not summary["devicesAndConfigurations"]
            or any(row["device"]["deviceId"] != device for row in summary["devicesAndConfigurations"])):
        raise RuntimeError(f"Unexpected result or device in {bundle}")
    receipts = verify_receipts((suite / "fixture.log").read_text())
    results = dict(runtime=runtime, start=pose, passed=summary["passedTests"], receipts=receipts)
    (suite / "results.json").write_text(json.dumps(results, indent=2) + "\n")
    print(f"{pose}: {summary['passedTests']} tests and all four input sequences passed", flush=True)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pose", choices=["both", "closed", "open"], default="both")
    parser.add_argument("--smoke", action="store_true", help="Only run the four live service transitions")
    parser.add_argument("--output", type=Path, help="New directory for logs and result bundles")
    options = parser.parse_args()
    os.chdir(ROOT)
    device, runtime = choose_device(os.environ.get("SIMULATOR_ID"))
    root = options.output or (ROOT / ".build" / datetime.datetime.now().strftime("Duo-%Y%m%d-%H%M%S"))
    root = root.resolve()
    root.mkdir(parents=True)
    simctl("bootstatus", device, "-b")
    poses = ["closed", "open"] if options.pose == "both" else [options.pose]
    failed = []
    for pose in poses:
        try:
            run_suite(device, runtime, pose, root, options.smoke)
        except (RuntimeError, subprocess.CalledProcessError) as error:
            failed.append(f"{pose}: {error}")
            print(failed[-1], file=sys.stderr, flush=True)
    if failed:
        raise RuntimeError(f"{len(failed)} starting position(s) failed. See {root}")

if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
