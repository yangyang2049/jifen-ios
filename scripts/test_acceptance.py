#!/usr/bin/env python3
"""jifen-ios 3.6.2 layered acceptance entry.

Local only: no scheduled services, no publishing, no external accounts.
Examples:
  python3 scripts/test_acceptance.py --plan quick
  python3 scripts/test_acceptance.py --plan acceptance --jobs 2
  python3 scripts/test_acceptance.py --plan nightly
  python3 scripts/test_acceptance.py --plan full --output docs/test-results-362.json
  python3 scripts/test_acceptance.py --rerun-failed docs/test-results-362.json
"""
from __future__ import annotations

import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timezone

ROOT = Path(__file__).resolve().parent.parent
ARTIFACTS_TOOL = ROOT / "scripts/test_artifacts.py"
CACHE_ROOT = Path.home() / "Library/Caches/jifen-ios-test-acceptance"
DEFAULT_DERIVED_DATA = os.environ.get(
    "JIFEN_DERIVED_DATA",
    str(Path.home() / "Library/Developer/Xcode/DerivedData/jifen-egwftqixeblfcjgeickwopmwemnl"),
)
SIMULATOR_LOCK_PREFIX = "sim-"

# Steps are ordered for readable reports. `resources` drive safe parallel locking:
# swiftpm (Packages/JifenCore/.build) and xcode (shared DerivedData + simulator) are disjoint.
STEPS = [
    {
        "id": "core",
        "layer": "L1/L2/L6",
        "kind": "swift-test",
        "description": "JifenCore 全量单测（含 rally-v1 550 条、随机压力、撤销/恢复、结束保护、放弃）",
        "command": ["swift", "test", "--package-path", "Packages/JifenCore"],
        "resources": ["swiftpm"],
        "min_tests": 540,
        "timeout": 900,
        "required": True,
    },
    {
        "id": "build",
        "layer": "L3",
        "kind": "xcodebuild-build",
        "description": "jifen 主 App 模拟器构建",
        "scheme": "jifen",
        "resources": ["xcode", "sim"],
        "timeout": 1200,
        "required": True,
    },
    {
        "id": "unit_critical",
        "layer": "L2/L5",
        "kind": "xcodebuild-test",
        "description": "关键 App 单测：Rally 会话、CoScoring 协议/日志、本地双设备房间",
        "scheme": "jifen",
        "only_testing": [
            "jifenTests/LocalDualDeviceRoomTests",
            "jifenTests/RallySessionStoreTests",
            "jifenTests/CoScoringProtocolTests",
            "jifenTests/CoScoringPendingJournalTests",
            "jifenTests/CoScoringS1ProtocolTests",
        ],
        "expected_tests": [
            "LocalDualDeviceRoomTests/testTwoIndependentDevicesJoinScoreAuthorizeRevokeAndFinish()",
            "LocalDualDeviceRoomTests/testPingPongDeuceWinnerAndOutOfOrderCommitAreCorrectAcrossTwoDevices()",
            "LocalDualDeviceRoomTests/testLocalRoomPingPongDoublesRotatesServerAndSurvivesRestart()",
        ],
        "resources": ["xcode", "sim"],
        "timeout": 1200,
        "required": True,
    },
    {
        "id": "unit_extended",
        "layer": "L3/L5",
        "kind": "xcodebuild-test",
        "description": "扩展集成单测：升级迁移/恢复、记录分享、手表交接、会员权益与广告门控、API 会话隔离",
        "scheme": "jifen",
        "only_testing": [
            "jifenTests/ResumeSessionLifecycleTests",
            "jifenTests/ScoreboardRecordV4Tests",
            "jifenTests/LocalizationIntegrityTests",
            "jifenTests/RecordShareTests",
            "jifenTests/PhoneWatchLinkServiceTests",
            "jifenTests/AccountDeletionRenewalTests",
            "jifenTests/APIClientSessionIsolationTests",
            "jifenTests/GuestMembershipEntitlementTests",
            "jifenTests/WeekendMembershipTests",
        ],
        "resources": ["xcode", "sim"],
        "timeout": 1800,
        "required": True,
    },
    {
        "id": "ui_language_orientation",
        "layer": "L3/L4",
        "kind": "xcodebuild-test",
        "description": "语言与横屏 UI：繁中烟测、横屏小组总览与二维码",
        "scheme": "jifen",
        "only_testing": [
            "jifenUITests/ZhHantSmokeUITests",
            "jifenUITests/GroupRedesignUITests/testLandscapeOverviewAndQR",
        ],
        "expected_tests": [
            "ZhHantSmokeUITests/testTabBarRendersTraditionalWithoutSimplifiedLeak()",
            "GroupRedesignUITests/testLandscapeOverviewAndQR()",
        ],
        "resources": ["xcode", "sim"],
        "timeout": 1200,
        "required": True,
    },
    {
        "id": "integration_local",
        "layer": "L5",
        "kind": "xcodebuild-test",
        "description": "独立双设备本地房间（XCTest，无云/无账号）",
        "scheme": "jifen",
        "only_testing": ["jifenTests/LocalDualDeviceRoomTests"],
        "expected_tests": [
            "LocalDualDeviceRoomTests/testTwoIndependentDevicesJoinScoreAuthorizeRevokeAndFinish()",
            "LocalDualDeviceRoomTests/testPingPongDeuceWinnerAndOutOfOrderCommitAreCorrectAcrossTwoDevices()",
            "LocalDualDeviceRoomTests/testLocalRoomPingPongDoublesRotatesServerAndSurvivesRestart()",
        ],
        "resources": ["xcode", "sim"],
        "timeout": 900,
        "required": True,
    },
    {
        "id": "ui_smoke",
        "layer": "L3/L4",
        "kind": "xcodebuild-test",
        "description": "记录分享 UI 流程（2 条 RecordShareFlowUITests）",
        "scheme": "jifen",
        "only_testing": ["jifenUITests/RecordShareFlowUITests"],
        "expected_tests": [
            "RecordShareFlowUITests/testPingPongNaturalFinishHighlightsShareAndSurvivesRoundTrips()",
            "RecordShareFlowUITests/testRecordDetailShareCardPresentsSystemSheetAndKeepsPage()",
        ],
        "resources": ["xcode", "sim"],
        "timeout": 900,
        "required": True,
    },
    {
        "id": "ui_minor_sports",
        "layer": "L3/L4",
        "kind": "xcodebuild-test",
        "description": "缺口项目 UI 冒烟：斗牛、网球双打、羽毛球双打、桌上足球双打目录→设置→计分板",
        "scheme": "jifen",
        "only_testing": ["jifenUITests/MinorSportsFlowUITests"],
        "expected_tests": [
            "MinorSportsFlowUITests/testMissingProjectsOpenSetupAndScoreboard()",
        ],
        "resources": ["xcode", "sim"],
        "timeout": 900,
        "required": True,
    },
    {
        "id": "unit_app",
        "layer": "L1-L3/L6",
        "kind": "xcodebuild-test",
        "description": "jifenTests 全量单测",
        "scheme": "jifen",
        "only_testing": ["jifenTests"],
        "resources": ["xcode", "sim"],
        "timeout": 3600,
        "required": True,
    },
    {
        "id": "ui_full",
        "layer": "L3/L4",
        "kind": "xcodebuild-test",
        "description": "默认方案全部非跳过 UI 测试（MainFlow 等）",
        "scheme": "jifen",
        "only_testing": ["jifenUITests"],
        "resources": ["xcode", "sim"],
        "timeout": 7200,
        "required": True,
    },
    {
        "id": "visual_smoke",
        "layer": "L4",
        "kind": "xcodebuild-test",
        "description": "VisualAudit 截图巡检抽检（乒乓球终局保持/下一局），同场景结果缓存复用",
        "scheme": "VisualAudit",
        "only_testing": ["jifenUITests/FullAppScreenshotUITests/testPingPongTerminalScoreHoldsBeforeNextSet"],
        "expected_tests": ["FullAppScreenshotUITests/testPingPongTerminalScoreHoldsBeforeNextSet()"],
        "resources": ["xcode", "sim"],
        "timeout": 900,
        "required": True,
        "screenshot_cache": True,
    },
    {
        "id": "visual_full",
        "layer": "L4",
        "kind": "xcodebuild-test",
        "description": "VisualAudit 全量截图巡检",
        "scheme": "VisualAudit",
        "only_testing": ["jifenUITests"],
        "resources": ["xcode", "sim"],
        "timeout": 7200,
        "required": True,
        "screenshot_cache": True,
    },
    {
        "id": "multi_player_release",
        "layer": "L3/L4",
        "kind": "multi-score-release",
        "description": "项目多人计分发布门禁（verify_multi_score_release.py：首触/翻页/双击退出 3 例）",
        "script": "scripts/verify_multi_score_release.py",
        "cases": 3,
        "resources": ["xcode", "sim"],
        "timeout": 1800,
        "required": True,
    },
    {
        "id": "ui_room_external",
        "layer": "L5",
        "kind": "external-xcodebuild-test",
        "description": "真实后端 + 账号的双机 CoScoring UI 套件（隔离房间环境）",
        "scheme": "jifen",
        "only_testing": [
            "jifenUITests/CoScoringHostFlowTests",
            "jifenUITests/CoScoringSetupTests",
            "jifenUITests/CoScoringProjectSwitchTests",
            "jifenUITests/CoScoringDisplayPanelTests",
            "jifenUITests/CoScoringRecentProjectTests",
            "jifenUITests/CoScoringGuestFlowTests",
            "jifenUITests/CoScoringCrossOSDisplayTests",
        ],
        "required_env": ["JIFEN_ROOM_INTEGRATION", "E2E_BASE_URL", "HOST_EMAIL", "HOST_PASSWORD", "GUEST_EMAIL", "GUEST_PASSWORD"],
        "external": True,
        "resources": ["xcode", "sim"],
        "timeout": 1800,
        "required": True,
    },
]

STEP_BY_ID = {step["id"]: step for step in STEPS}
PLAN_STEPS = {
    "quick": ["core", "build", "unit_critical", "integration_local"],
    "acceptance": ["core", "build", "unit_critical", "unit_extended", "integration_local", "ui_smoke", "ui_language_orientation", "ui_minor_sports"],
    "visual": ["visual_smoke"],
    "room": ["integration_local"],
    # `nightly` and `full` use broad superset steps only:
    # - unit_app already contains unit_critical/unit_extended/integration_local
    # - ui_full already contains ui_smoke/ui_language_orientation/ui_minor_sports
    # - visual_full already contains visual_smoke
    # Both include the mandatory project multiplayer release gate.
    # `nightly` is the complete local regression set; `full` is the release gate and
    # additionally requires isolated loopback backend/accounts for ui_room_external.
    "nightly": ["core", "build", "unit_app", "ui_full", "visual_full", "multi_player_release"],
    "full": ["core", "build", "unit_app", "ui_full", "visual_full", "multi_player_release", "ui_room_external"],
}


def scope_for_plan(plan: str, steps_override: bool = False) -> str:
    """Only an explicit `--plan full` run may claim complete release scope."""
    if steps_override:
        return "subset"
    if plan == "full":
        return "full_release"
    if plan == "nightly":
        return "nightly_local"
    return "subset"


def utc_stamp() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def run_cmd(cmd, cwd=ROOT, timeout=120, log_path=None):
    if log_path:
        log_path.parent.mkdir(parents=True, exist_ok=True)
        with open(log_path, "w", encoding="utf-8") as handle:
            proc = subprocess.run(
                cmd, cwd=str(cwd), stdout=handle, stderr=subprocess.STDOUT,
                timeout=timeout, text=True,
            )
        return proc.returncode, log_path.read_text(encoding="utf-8", errors="replace")
    proc = subprocess.run(cmd, cwd=str(cwd), capture_output=True, text=True, timeout=timeout)
    return proc.returncode, (proc.stdout or "") + (proc.stderr or "")


def detect_device(explicit: str | None) -> dict:
    if explicit:
        udid = explicit
    else:
        udid = os.environ.get("JIFEN_TEST_DEVICE", "").strip()
    if not udid:
        code, text = run_cmd(["xcrun", "simctl", "list", "devices", "booted", "-j"], timeout=60)
        if code == 0:
            data = json.loads(text)
            for runtime, devices in data.get("devices", {}).items():
                if "watchOS" in runtime:
                    continue
                for device in devices:
                    if device.get("state") == "Booted" and "Watch" not in device.get("name", "") and "iPad" not in device.get("name", ""):
                        udid = device["udid"]
                        break
                if udid:
                    break
    if not udid:
        raise SystemExit("No booted iPhone simulator found; pass --device <udid> or set JIFEN_TEST_DEVICE")
    code, text = run_cmd(["xcrun", "simctl", "list", "devices", "-j"], timeout=60)
    name = os_name = model = ""
    if code == 0:
        for runtime, devices in json.loads(text).get("devices", {}).items():
            for device in devices:
                if device.get("udid") == udid:
                    name = device.get("name", "")
                    os_name = runtime.rsplit(".", 1)[-1].replace("iOS-", "iOS ")
                    model = "iPhone Simulator"
    return {"udid": udid, "name": name, "os": os_name, "model": model, "kind": "simulator"}


def destination(device: dict) -> str:
    return f"platform=iOS Simulator,id={device['udid']}"


def project_versions() -> dict:
    text = (ROOT / "jifen.xcodeproj/project.pbxproj").read_text(encoding="utf-8")
    version = re.search(r"MARKETING_VERSION = ([^;]+);", text)
    build = re.search(r"CURRENT_PROJECT_VERSION = ([^;]+);", text)
    return {
        "name": "全能计分器 iOS",
        "marketingVersion": version.group(1).strip() if version else "",
        "build": build.group(1).strip() if build else "",
    }


def repo_state() -> dict:
    head = run_cmd(["git", "rev-parse", "HEAD"], timeout=30)[1].strip()
    short = run_cmd(["git", "rev-parse", "--short", "HEAD"], timeout=30)[1].strip()
    status = run_cmd(["git", "status", "--porcelain=v1"], timeout=30)[1]
    # 生成在仓库 docs/ 下的报告/机读结果不能反过来改变源码指纹，否则每次写报告都会让截图缓存失效。
    status_for_hash = "\n".join(
        line for line in status.splitlines()
        if not (line.startswith("?? ") and line[3:].strip().strip('"').startswith("docs/"))
    )
    diff = subprocess.run(["git", "diff", "HEAD", "--binary"], cwd=str(ROOT), capture_output=True).stdout
    digest = hashlib.sha256()
    digest.update(head.encode())
    digest.update(status_for_hash.encode())
    digest.update(diff)
    for line in status_for_hash.splitlines():
        if line.startswith("?? "):
            path = ROOT / line[3:].strip().strip('"')
            if path.is_file() and path.stat().st_size < 2_000_000:
                digest.update(str(path.relative_to(ROOT)).encode())
                digest.update(path.read_bytes())
    dirty = bool(status.strip())
    return {
        "head": short,
        "headFull": head,
        "dirty": dirty,
        "dirtyFiles": len(status.splitlines()),
        "fingerprint": digest.hexdigest()[:16],
    }


class ResourceLocks:
    def __init__(self):
        self.lock_dir = CACHE_ROOT / "locks"
        self.lock_dir.mkdir(parents=True, exist_ok=True)

    def acquire(self, resources, device):
        keys = []
        for resource in resources:
            keys.append(resource if resource != "sim" else SIMULATOR_LOCK_PREFIX + device["udid"][:8])
        handles = []
        for key in sorted(keys):
            handle = open(self.lock_dir / f"{key}.lock", "w")
            fcntl.flock(handle, fcntl.LOCK_EX)
            handles.append(handle)
        return handles


def parse_swift_test(text: str) -> dict:
    # Only count individual test lines; the final "Test run with N tests ... passed"
    # summary line must not be treated as an additional passed test.
    passed = len(re.findall(r"✔ Test (?!run with ).+ passed", text))
    failed = len(re.findall(r"✘ Test .+ failed", text))
    skipped = len(re.findall(r"Test (?!run with ).+ skipped", text))
    summary = re.findall(r"Test run with (\d+) tests? in (\d+) suites? (passed|failed)", text)
    if summary:
        passed = int(summary[-1][0]) if summary[-1][2] == "passed" else passed
    return {"passed": passed, "failed": failed, "skipped": skipped, "total": passed + failed + skipped}


def parse_xcresult(bundle: Path, expected: list[str] | None) -> dict:
    if not bundle.exists():
        return {"ok": False, "reason": "missing_xcresult", "reasons": ["missing_xcresult"], "planned": 0, "passed": 0, "failed": 0, "skipped": 0}
    code, text = run_cmd(["xcrun", "xcresulttool", "get", "test-results", "summary", "--path", str(bundle)], timeout=120)
    if code != 0:
        return {"ok": False, "reason": "unreadable_xcresult", "reasons": ["unreadable_xcresult"], "planned": 0, "passed": 0, "failed": 0, "skipped": 0}
    try:
        summary = json.loads(text)
    except json.JSONDecodeError:
        return {"ok": False, "reason": "invalid_xcresult_summary", "reasons": ["invalid_xcresult_summary"], "planned": 0, "passed": 0, "failed": 0, "skipped": 0}
    total = int(summary.get("totalTestCount", 0))
    passed = int(summary.get("passedTests", 0))
    failed = int(summary.get("failedTests", 0))
    skipped = int(summary.get("skippedTests", 0))
    names = []
    code_t, text_t = run_cmd(["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", str(bundle)], timeout=120)
    if code_t == 0:
        try:
            def walk(node):
                if node.get("nodeType") == "Test Case":
                    names.append(node.get("nodeIdentifier") or node.get("name") or "")
                for child in node.get("children", []) or []:
                    walk(child)
            for root in json.loads(text_t).get("testNodes", []):
                walk(root)
        except Exception:
            pass
    missing_expected = [name for name in (expected or []) if not any(name in seen or seen in name for seen in names)]
    reasons = []
    if total == 0 or passed == 0:
        reasons.append("zero_tests")
    if failed:
        reasons.append(f"failed_tests:{failed}")
    if skipped:
        reasons.append(f"skipped_tests:{skipped}")
    if missing_expected:
        reasons.append("missing_expected:" + ",".join(missing_expected))
    if summary.get("result") != "Passed" and not reasons:
        reasons.append("result_" + str(summary.get("result")))
    return {
        "ok": not reasons,
        "reasons": reasons,
        "planned": total,
        "passed": passed,
        "failed": failed,
        "skipped": skipped,
        "executed": passed + failed,
        "tests": names,
        "result": summary.get("result"),
        "failures": [f.get("failureText", "") for f in summary.get("testFailures", [])][:10],
        "devices": summary.get("devicesAndConfigurations", []),
    }


def build_step_command(step: dict, device: dict, derived_data: str) -> list[str]:
    base = [
        "xcodebuild", "-project", "jifen.xcodeproj", "-scheme", step["scheme"],
        "-destination", destination(device), "-derivedDataPath", derived_data,
    ]
    if step["kind"].startswith("external"):
        base += ["-parallel-testing-enabled", "NO"]
        for item in step["only_testing"]:
            base += ["-only-testing:" + item]
        return base + ["test"]
    if step["kind"] == "xcodebuild-build":
        return base + ["build"]
    base += ["-parallel-testing-enabled", "NO"]
    for item in step.get("only_testing", []):
        base += ["-only-testing:" + item]
    return base + ["test"]


def screenshot_cache_path(step, device, fingerprint) -> Path:
    only = ",".join(step.get("only_testing", []))
    key = hashlib.sha256(f"{step['scheme']}|{only}|{fingerprint}|{device['udid']}".encode()).hexdigest()[:20]
    return CACHE_ROOT / "screenshots" / f"{step['id']}-{key}.json"


def execute_step(step, context, batch_dir: Path):
    started = time.time()
    log_path = batch_dir / f"{step['id']}.log"
    result_bundle = batch_dir / f"{step['id']}.xcresult"
    entry = {
        "id": step["id"],
        "layer": step["layer"],
        "description": step["description"],
        "kind": step["kind"],
        "status": "not_run",
        "required": bool(step.get("required", True)),
        "external": bool(step.get("external", False)),
        "reused": False,
        "exitCode": None,
        "durationSeconds": 0.0,
        "counts": {"planned": 0, "passed": 0, "failed": 0, "skipped": 0, "executed": 0},
        "command": [],
        "log": str(log_path),
        "report": None,
        "gate": {"ok": False, "reasons": []},
    }
    if step.get("required_env"):
        missing = [name for name in step["required_env"] if not os.environ.get(name)]
        if missing:
            entry["status"] = "not_run"
            entry["gate"] = {"ok": False, "reasons": ["missing_env:" + ",".join(missing)]}
            entry["command"] = ["env", *step["required_env"], "xcodebuild", "..."]
            return entry

    if step.get("screenshot_cache") and context.get("reuse_cache"):
        cache_file = screenshot_cache_path(step, context["device"], context["repo"]["fingerprint"])
        if cache_file.exists():
            try:
                cached = json.loads(cache_file.read_text())
                cached_bundle = Path(cached.get("report") or "")
                if cached.get("ok") and cached_bundle.exists():
                    entry.update({
                        "status": "passed",
                        "reused": True,
                        "durationSeconds": 0.0,
                        "counts": cached.get("counts", entry["counts"]),
                        "report": str(cached_bundle),
                        "log": cached.get("log", entry["log"]),
                        "gate": {"ok": True, "reasons": ["reused_same_scenario_cache"]},
                        "command": cached.get("command", []),
                    })
                    return entry
            except Exception:
                pass

    handles = context["locks"].acquire(step["resources"], context["device"])
    try:
        if step["kind"] == "multi-score-release":
            cmd = [
                sys.executable, str(ROOT / step.get("script", "scripts/verify_multi_score_release.py")),
                "--simulator", context["device"]["udid"],
                "--derived-data", context["derived_data"],
            ]
            entry["command"] = cmd
            code, text = run_cmd(cmd, timeout=step.get("timeout", 1800), log_path=log_path)
            entry["exitCode"] = code
            expected_cases = int(step.get("cases", 3))
            passed_match = re.search(r"Multiplayer release gate passed \((\d+) cases\)", text)
            evidence_match = re.search(r"^Evidence:\s*(.+)$", text, re.MULTILINE)
            if evidence_match:
                entry["innerBatch"] = evidence_match.group(1).strip()
            reasons = []
            if code != 0:
                reasons.append(f"exit_code:{code}")
            if not passed_match:
                reasons.append("missing_pass_marker")
            elif int(passed_match.group(1)) != expected_cases:
                reasons.append(f"cases:{passed_match.group(1)}!={expected_cases}")
            if "Incomplete multiplayer release gate" in text:
                reasons.append("incomplete_multiplayer_gate")
            ok = code == 0 and not reasons
            entry["counts"] = {
                "planned": expected_cases,
                "passed": expected_cases if ok else 0,
                "failed": 0 if ok else expected_cases,
                "skipped": 0,
                "executed": expected_cases,
            }
            entry["report"] = str(log_path)
            entry["gate"] = {"ok": ok, "reasons": reasons}
            entry["status"] = "passed" if ok else "failed"
        elif step["kind"] == "swift-test":
            cmd = step["command"]
            entry["command"] = cmd
            timeout = step.get("timeout", 900)
            code, text = run_cmd(cmd, timeout=timeout, log_path=log_path)
            counts = parse_swift_test(text)
            entry.update({
                "exitCode": code,
                "counts": {
                    "planned": counts["total"], "passed": counts["passed"], "failed": counts["failed"],
                    "skipped": counts["skipped"], "executed": counts["passed"] + counts["failed"],
                },
                "report": str(log_path),
            })
            reasons = []
            if code != 0:
                reasons.append(f"exit_code:{code}")
            if counts["passed"] == 0:
                reasons.append("zero_tests")
            if counts["failed"]:
                reasons.append(f"failed_tests:{counts['failed']}")
            if counts["skipped"]:
                reasons.append(f"skipped_tests:{counts['skipped']}")
            if counts["passed"] < int(step.get("min_tests", 1)):
                reasons.append(f"below_min_tests:{counts['passed']}<{step.get('min_tests')}")
            entry["gate"] = {"ok": not reasons, "reasons": reasons}
            entry["status"] = "passed" if not reasons else "failed"
        else:
            cmd = build_step_command(step, context["device"], context["derived_data"])
            if step["kind"] != "xcodebuild-build":
                cmd = cmd[:-1] + ["-resultBundlePath", str(result_bundle), cmd[-1]]
            entry["command"] = cmd
            timeout = step.get("timeout", 1200)
            code, text = run_cmd(cmd, timeout=timeout, log_path=log_path)
            entry["exitCode"] = code
            if step["kind"] == "xcodebuild-build":
                ok = code == 0 and "BUILD SUCCEEDED" in text
                entry["status"] = "passed" if ok else "failed"
                entry["gate"] = {"ok": ok, "reasons": [] if ok else [f"build_failed:{code}"]}
                entry["counts"] = {"planned": 1, "passed": 1 if ok else 0, "failed": 0 if ok else 1, "skipped": 0, "executed": 1}
                entry["report"] = str(log_path)
            else:
                parsed = parse_xcresult(result_bundle, step.get("expected_tests"))
                entry["counts"] = {k: parsed.get(k, 0) for k in ("planned", "passed", "failed", "skipped", "executed")}
                entry["report"] = str(result_bundle) if result_bundle.exists() else None
                reasons = list(parsed.get("reasons", []))
                if code != 0 and not reasons:
                    reasons.append(f"exit_code:{code}")
                if parsed.get("missing_expected") and "missing_expected" not in " ".join(reasons):
                    pass
                rates_failures = parsed.get("failures") or []
                if rates_failures:
                    reasons.append("failure_details:" + " | ".join(rates_failures)[:400])
                ok = code == 0 and parsed.get("ok") and not reasons
                entry["gate"] = {"ok": bool(ok), "reasons": reasons}
                entry["status"] = "passed" if ok else "failed"
                entry["expectedTests"] = step.get("expected_tests", [])
                if step.get("screenshot_cache") and ok:
                    cache_file = screenshot_cache_path(step, context["device"], context["repo"]["fingerprint"])
                    cache_file.parent.mkdir(parents=True, exist_ok=True)
                    cache_file.write_text(json.dumps({
                        "ok": True,
                        "report": str(result_bundle),
                        "log": str(log_path),
                        "counts": entry["counts"],
                        "command": cmd,
                        "createdAt": utc_stamp(),
                    }, ensure_ascii=False, indent=2), encoding="utf-8")
    except subprocess.TimeoutExpired:
        entry["status"] = "failed"
        entry["gate"] = {"ok": False, "reasons": [f"timeout:{step.get('timeout')}"]}
    except Exception as error:
        entry["status"] = "failed"
        entry["gate"] = {"ok": False, "reasons": [f"exception:{error}"]}
    finally:
        for handle in handles:
            try:
                fcntl.flock(handle, fcntl.LOCK_UN)
                handle.close()
            except Exception:
                pass
    entry["durationSeconds"] = round(time.time() - started, 3)
    return entry


def summarize(entries, selected_ids=None, scope="subset"):
    """Fail-closed summary for the selected plan.

    Rejects empty plans, missing selected results, duplicate results/selected ids,
    required steps that did not pass/execute, and malformed pass entries.
    `gatePassed`/`subsetPassed` describe the selected plan only; `releaseGatePassed`
    is true only for an explicit complete `full` plan where every release step
    (including multiplayer release gate and external room UI) passed.
    """
    gate_reasons = []
    raw_entries = list(entries or [])
    selected = None
    if selected_ids is not None:
        selected = list(selected_ids)
        if not selected:
            gate_reasons.append("empty_plan")
        seen_selected = set()
        for sid in selected:
            if not isinstance(sid, str) or not sid:
                gate_reasons.append("invalid_selected_id")
                continue
            if sid in seen_selected:
                gate_reasons.append(f"duplicate_selected:{sid}")
            seen_selected.add(sid)

    by_id = {}
    for entry in raw_entries:
        eid = entry.get("id") if isinstance(entry, dict) else None
        if not isinstance(eid, str) or not eid:
            gate_reasons.append("invalid_result_entry")
            continue
        if eid in by_id:
            gate_reasons.append(f"duplicate_result:{eid}")
            continue
        by_id[eid] = entry

    if selected is None:
        if not raw_entries:
            gate_reasons.append("empty_plan")
        scoped = raw_entries
        planned = len(raw_entries)
    else:
        scoped = []
        for sid in selected:
            if not isinstance(sid, str) or not sid:
                continue
            if sid in by_id:
                scoped.append(by_id[sid])
            else:
                gate_reasons.append(f"missing_result:{sid}")
        planned = len(selected)

    for entry in scoped:
        eid = entry.get("id", "<invalid>")
        status = entry.get("status")
        gate = entry.get("gate")
        counts = entry.get("counts") or {}
        required = bool(entry.get("required", True))
        if status not in {"passed", "failed", "skipped", "not_run"}:
            gate_reasons.append(f"invalid_status:{eid}:{status}")
        if status == "passed":
            if isinstance(gate, dict):
                if not gate.get("ok", False):
                    gate_reasons.append(f"gate_not_ok:{eid}")
            else:
                gate_reasons.append(f"missing_gate:{eid}")
            if int(counts.get("failed", 0) or 0) > 0:
                gate_reasons.append(f"failed_tests:{eid}")
            if int(counts.get("skipped", 0) or 0) > 0:
                gate_reasons.append(f"skipped_tests:{eid}")
            if int(counts.get("passed", 0) or 0) <= 0:
                gate_reasons.append(f"zero_passed:{eid}")
            executed = counts.get("executed")
            if executed is None:
                executed = int(counts.get("passed", 0) or 0) + int(counts.get("failed", 0) or 0)
            if int(executed or 0) <= 0:
                gate_reasons.append(f"not_executed:{eid}")
        if required:
            if status != "passed":
                gate_reasons.append(f"required_not_passed:{eid}")
                if status in {"not_run", "skipped"}:
                    gate_reasons.append(f"required_not_executed:{eid}")
            else:
                executed = counts.get("executed")
                if executed is None:
                    executed = int(counts.get("passed", 0) or 0) + int(counts.get("failed", 0) or 0)
                if int(executed or 0) <= 0:
                    gate_reasons.append(f"required_not_executed:{eid}")

    gate_reasons = list(dict.fromkeys(gate_reasons))
    summary = {
        "planned": planned,
        "passed": sum(1 for e in scoped if e.get("status") == "passed"),
        "failed": sum(1 for e in scoped if e.get("status") == "failed"),
        "skipped": sum(1 for e in scoped if e.get("status") == "skipped"),
        "notRun": sum(1 for e in scoped if e.get("status") == "not_run"),
        "reused": sum(1 for e in scoped if e.get("reused")),
        "totalDurationSeconds": round(sum(e.get("durationSeconds", 0.0) or 0.0 for e in scoped), 3),
    }
    summary["gatePassed"] = not gate_reasons and summary["planned"] > 0
    summary["subsetPassed"] = summary["gatePassed"]
    summary["scope"] = scope
    summary["gateReasons"] = gate_reasons

    release_reasons = []
    if scope != "full_release":
        release_reasons.append(f"scope_not_full_release:{scope}")
    else:
        release_ids = PLAN_STEPS.get("full", [])
        if selected is None:
            release_reasons.append("missing_selected_ids_for_release")
        else:
            selected_set = set(selected)
            for release_id in release_ids:
                if release_id not in selected_set:
                    release_reasons.append(f"missing_release_step:{release_id}")
            extra = sorted(selected_set - set(release_ids))
            if extra:
                release_reasons.append("unexpected_release_steps:" + ",".join(extra))
    if not summary["gatePassed"]:
        release_reasons.append("gate_failed")
    release_reasons = list(dict.fromkeys(release_reasons))
    summary["releaseGatePassed"] = summary["gatePassed"] and not release_reasons
    summary["releaseGateReasons"] = release_reasons
    return summary


def create_batch(label: str) -> Path:
    proc = subprocess.run(
        [sys.executable, str(ARTIFACTS_TOOL), "new-run", label, "--active"],
        cwd=str(ROOT), capture_output=True, text=True, check=True,
    )
    return Path(proc.stdout.strip().splitlines()[-1])


def finish_batch(batch: Path, failed: bool):
    cmd = [sys.executable, str(ARTIFACTS_TOOL), "finish", str(batch)]
    if failed:
        cmd.append("--failed")
    subprocess.run(cmd, cwd=str(ROOT), capture_output=True, text=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--plan", choices=sorted(PLAN_STEPS), default="acceptance")
    parser.add_argument("--steps", help="Comma separated step ids (overrides --plan)")
    parser.add_argument("--device", help="iOS simulator UDID")
    parser.add_argument("--derived-data", default=DEFAULT_DERIVED_DATA)
    parser.add_argument("--jobs", type=int, default=1, help="Safe parallel jobs (locks protect shared resources)")
    parser.add_argument("--label", default="ios-acceptance")
    parser.add_argument("--output", default=str(ROOT / "docs/test-results-362.json"))
    parser.add_argument("--rerun-failed", help="Previous machine-readable result JSON; run only failed steps")
    parser.add_argument("--no-screenshot-cache", action="store_true")
    parser.add_argument("--no-artifact-batch", action="store_true", help="Write logs under cache dir instead of managed batch")
    args = parser.parse_args()

    previous = None
    selected_ids = []
    if args.rerun_failed:
        previous = json.loads(Path(args.rerun_failed).read_text(encoding="utf-8"))
        selected_ids = [e["id"] for e in previous.get("steps", []) if e.get("status") == "failed"]
        if not selected_ids:
            print("No failed steps to rerun in", args.rerun_failed)
            return 0
    elif args.steps:
        selected_ids = [item.strip() for item in args.steps.split(",") if item.strip()]
        unknown = [i for i in selected_ids if i not in STEP_BY_ID]
        if unknown:
            raise SystemExit("Unknown steps: " + ", ".join(unknown))
    else:
        selected_ids = list(PLAN_STEPS[args.plan])
    if not selected_ids:
        raise SystemExit("Empty step plan; nothing selected")
    duplicates = sorted({sid for sid in selected_ids if selected_ids.count(sid) > 1})
    if duplicates:
        raise SystemExit("Duplicate step ids: " + ", ".join(duplicates))
    base_scope = scope_for_plan(args.plan, steps_override=bool(args.steps))
    previous_scope = "subset"
    if args.rerun_failed:
        previous_scope = previous.get("scope") or ""
        if previous_scope not in {"subset", "nightly_local", "full_release"}:
            prev_selected = previous.get("selectedSteps") or [e["id"] for e in previous.get("steps", [])]
            if (previous.get("plan") == "full"
                    and len(prev_selected) == len(PLAN_STEPS["full"])
                    and set(prev_selected) == set(PLAN_STEPS["full"])):
                previous_scope = "full_release"
            elif previous.get("plan") == "nightly":
                previous_scope = "nightly_local"
            else:
                previous_scope = "subset"

    device = detect_device(args.device)
    repo = repo_state()
    versions = project_versions()
    CACHE_ROOT.mkdir(parents=True, exist_ok=True)
    if args.no_artifact_batch:
        batch = CACHE_ROOT / "runs" / f"{datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S')}-{args.label}"
        batch.mkdir(parents=True, exist_ok=True)
    else:
        batch = create_batch(args.label)

    context = {
        "device": device,
        "repo": repo,
        "derived_data": args.derived_data,
        "locks": ResourceLocks(),
        "reuse_cache": not args.no_screenshot_cache,
    }
    started = time.time()
    entries_by_id = {}
    to_run = [STEP_BY_ID[i] for i in selected_ids]
    failed = True
    try:
        if args.jobs <= 1:
            for step in to_run:
                entry = execute_step(step, context, batch)
                entries_by_id[step["id"]] = entry
                print(f"[{entry['status']:7}] {step['id']} ({entry['durationSeconds']:.1f}s) {entry['gate'].get('reasons') or ''}", flush=True)
        else:
            with ThreadPoolExecutor(max_workers=args.jobs) as pool:
                futures = {pool.submit(execute_step, step, context, batch): step for step in to_run}
                for future in as_completed(futures):
                    step = futures[future]
                    entry = future.result()
                    entries_by_id[step["id"]] = entry
                    print(f"[{entry['status']:7}] {step['id']} ({entry['durationSeconds']:.1f}s) {entry['gate'].get('reasons') or ''}", flush=True)
        ordered = []
        for step in STEPS:
            if step["id"] in entries_by_id:
                ordered.append(entries_by_id[step["id"]])
            else:
                reason = "rerun_scope" if args.rerun_failed else "not_in_plan"
                ordered.append({
                    "id": step["id"], "layer": step["layer"], "description": step["description"],
                    "kind": step["kind"], "status": "not_run", "required": bool(step.get("required", True)),
                    "external": bool(step.get("external", False)), "reused": False, "exitCode": None,
                    "durationSeconds": 0.0,
                    "counts": {"planned": 0, "passed": 0, "failed": 0, "skipped": 0, "executed": 0},
                    "command": [], "log": None, "report": None,
                    "gate": {"ok": False, "reasons": [reason]},
                })
        summary = summarize(ordered, selected_ids, scope=(previous_scope if args.rerun_failed else base_scope))
        summary["durationSeconds"] = round(time.time() - started, 3)
        gaps = [
            {
                "id": "ui_room_external",
                "status": "not_run" if not os.environ.get("E2E_BASE_URL") else "available",
                "reason": "需要隔离后端的 E2E_BASE_URL 与双账号；当前无隔离房间服务",
            },
            {
                "id": "real_device_watch_handoff",
                "status": "not_run",
                "reason": "iPhone SE 2 真机已完成构建/覆盖安装（保留数据）/启动首页，未在真机自动导航或跑测试；未连接 Apple Watch；模拟器结果不冒充真机",
            },
            {
                "id": "collab_cast_member_ads",
                "status": "not_run",
                "reason": "投屏/手表/会员广告需隔离账号与后端正向数据；本轮以本地房间与单测覆盖为主",
            },
        ]
        result = {
            "schema": 1,
            "product": "jifen-ios",
            "generatedAt": utc_stamp(),
            "version": versions,
            "revision": repo,
            "device": device,
            "plan": args.plan,
            "selectedSteps": selected_ids,
            "scope": previous_scope if args.rerun_failed else base_scope,
            "releasePlan": PLAN_STEPS["full"],
            "jobs": args.jobs,
            "rerunOf": args.rerun_failed,
            "batch": str(batch),
            "summary": summary,
            "steps": ordered,
            "gaps": gaps,
            "artifacts": {
                "batch": str(batch),
                "logs": [e["log"] for e in ordered if e.get("log")],
                "reports": [e["report"] for e in ordered if e.get("report")],
                "retention": "位于仓库外 ~/Library/Developer/jifen-ios-test-artifacts/runs/，按 AGENTS.md 14 天保留；报告引用路径随批次过期。",
            },
        }
        output = Path(args.output)
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        failed = summary["failed"] > 0 or not summary["gatePassed"]
        if previous and args.rerun_failed:
            merged = dict(previous)
            prev_steps = {e["id"]: e for e in previous.get("steps", [])}
            for entry in ordered:
                if entry["id"] in selected_ids:
                    prev_steps[entry["id"]] = entry
            merged["steps"] = [prev_steps.get(step["id"], next(e for e in ordered if e["id"] == step["id"])) for step in STEPS]
            merged_scope = previous.get("selectedSteps") or [step["id"] for step in STEPS]
            merged["summary"] = summarize(merged["steps"], merged_scope, scope=previous_scope)
            merged["scope"] = previous_scope
            merged["releasePlan"] = PLAN_STEPS["full"]
            merged["summary"]["durationSeconds"] = summary["durationSeconds"]
            merged["generatedAt"] = result["generatedAt"]
            merged["rerunOf"] = args.rerun_failed
            merged["batch"] = result["batch"]
            output.write_text(json.dumps(merged, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
            failed = merged["summary"]["failed"] > 0 or not merged["summary"]["gatePassed"]
        print(json.dumps({"batch": str(batch), "output": str(output), "summary": summary}, ensure_ascii=False))
    finally:
        if not args.no_artifact_batch:
            finish_batch(batch, failed=failed)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
