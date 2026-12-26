#!/usr/bin/env python3
"""Isolated two-device CoScoring room entry for jifen-ios 3.6.2.

Default mode `local` is fully self-contained (no backend, no account, no network):
it runs jifenTests/LocalDualDeviceRoomTests, where two independent device copies
commit/receive real JifenCore S1 checkpoints through an in-memory local room.

Optional mode `room-ui` runs the restored CoScoringHostFlowTests / GuestFlowTests
against a prepared loopback server (http://127.0.0.1:<port>) on two simulators.
It requires isolated credentials and a pre-created ROOM_CODE; it never targets a
remote server or a real account.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

SCRIPTS = Path(__file__).resolve().parent
ROOT = SCRIPTS.parent
sys.path.insert(0, str(SCRIPTS))
import test_acceptance as acceptance  # noqa: E402


def run_local(args) -> int:
    output = args.output
    cmd = [
        sys.executable, str(SCRIPTS / "test_acceptance.py"),
        "--plan", "room",
        "--label", "ios-room-local",
        "--output", output,
        "--jobs", "1",
    ]
    if args.device:
        cmd += ["--device", args.device]
    if args.derived_data:
        cmd += ["--derived-data", args.derived_data]
    proc = subprocess.run(cmd, cwd=str(ROOT))
    return proc.returncode


def run_room_ui(args) -> int:
    required = [
        "JIFEN_ROOM_INTEGRATION", "E2E_BASE_URL", "ROOM_CODE",
        "HOST_EMAIL", "HOST_PASSWORD", "GUEST_EMAIL", "GUEST_PASSWORD",
    ]
    missing = [key for key in required if not os.environ.get(key)]
    if missing:
        print("room-ui mode requires isolated environment: " + ", ".join(missing), file=sys.stderr)
        return 2
    base_url = os.environ["E2E_BASE_URL"]
    if not base_url.startswith("http://127.0.0.1:"):
        print("E2E_BASE_URL must be http://127.0.0.1:<port> (loopback only)", file=sys.stderr)
        return 2
    if len(os.environ.get("ROOM_CODE", "")) != 6:
        print("ROOM_CODE must be six digits", file=sys.stderr)
        return 2
    if not args.host_device or not args.guest_device or args.host_device == args.guest_device:
        print("room-ui mode requires --host-device and --guest-device distinct simulator UDIDs", file=sys.stderr)
        return 2
    host_device = acceptance.detect_device(args.host_device)
    guest_device = acceptance.detect_device(args.guest_device)
    repo = acceptance.repo_state()
    batch = acceptance.create_batch("ios-room-ui")
    derived = args.derived_data or acceptance.DEFAULT_DERIVED_DATA

    roles = [
        ("host", host_device, ["jifenUITests/CoScoringHostFlowTests", "jifenUITests/CoScoringSetupTests",
                               "jifenUITests/CoScoringProjectSwitchTests", "jifenUITests/CoScoringDisplayPanelTests",
                               "jifenUITests/CoScoringRecentProjectTests"]),
        ("guest", guest_device, ["jifenUITests/CoScoringGuestFlowTests", "jifenUITests/CoScoringCrossOSDisplayTests"]),
    ]

    def run_role(role, device, only_testing):
        started = time.time()
        log_path = batch / f"{role}.log"
        report = batch / f"{role}.xcresult"
        # Two simulators can run in parallel, but concurrent xcodebuild processes
        # must not share one DerivedData database; isolate them per role.
        role_derived = str(Path(derived) / f"room-{role}")
        cmd = [
            "xcodebuild", "-project", "jifen.xcodeproj", "-scheme", "jifen",
            "-destination", acceptance.destination(device), "-derivedDataPath", role_derived,
            "-parallel-testing-enabled", "NO",
        ]
        for item in only_testing:
            cmd += ["-only-testing:" + item]
        cmd += ["-resultBundlePath", str(report), "test"]
        with open(log_path, "w", encoding="utf-8") as handle:
            code = subprocess.run(cmd, cwd=str(ROOT), stdout=handle, stderr=subprocess.STDOUT).returncode
        parsed = acceptance.parse_xcresult(report, None)
        ok = code == 0 and parsed.get("ok")
        return {
            "id": role, "device": device, "status": "passed" if ok else "failed",
            "exitCode": code, "durationSeconds": round(time.time() - started, 3),
            "counts": {k: parsed.get(k, 0) for k in ("planned", "passed", "failed", "skipped", "executed")},
            "report": str(report) if report.exists() else None,
            "log": str(log_path),
            "gate": {"ok": bool(ok), "reasons": parsed.get("reasons", [])},
            "command": cmd,
        }

    failed = True
    try:
        with ThreadPoolExecutor(max_workers=2) as pool:
            futures = [pool.submit(run_role, role, device, only) for role, device, only in roles]
            results = [future.result() for future in futures]
        failed = any(item["status"] != "passed" for item in results)
        result = {
            "schema": 1, "product": "jifen-ios", "mode": "room-ui", "generatedAt": acceptance.utc_stamp(),
            "revision": repo, "version": acceptance.project_versions(), "batch": str(batch),
            "summary": {
                "passed": sum(1 for r in results if r["status"] == "passed"),
                "failed": sum(1 for r in results if r["status"] == "failed"),
            },
            "roles": results,
        }
        output = Path(args.output)
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(json.dumps({"batch": str(batch), "output": str(output), "summary": result["summary"]}))
    finally:
        acceptance.finish_batch(batch, failed=failed)
    return 1 if failed else 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--mode", choices=["local", "room-ui"], default="local")
    parser.add_argument("--device", help="Simulator UDID for local mode")
    parser.add_argument("--host-device", help="Simulator UDID for host in room-ui mode")
    parser.add_argument("--guest-device", help="Simulator UDID for guest in room-ui mode")
    parser.add_argument("--derived-data", default=acceptance.DEFAULT_DERIVED_DATA)
    parser.add_argument("--output", default=str(ROOT / "docs/test-results-room-362.json"))
    args = parser.parse_args()
    if args.mode == "local":
        return run_local(args)
    return run_room_ui(args)


if __name__ == "__main__":
    sys.exit(main())