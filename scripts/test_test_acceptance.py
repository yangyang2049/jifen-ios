#!/usr/bin/env python3
"""反向门禁测试：确保 summarize 不会把缺结果、重复结果、空计划或必测未执行判为通过。"""
import copy
import unittest

import test_acceptance as acceptance


def make_entry(step_id, *, status="passed", required=True, gate_ok=True, executed=1,
               passed=1, failed=0, skipped=0, reused=False):
    return {
        "id": step_id,
        "status": status,
        "required": required,
        "reused": reused,
        "durationSeconds": 0.1,
        "counts": {
            "planned": passed + failed + skipped,
            "passed": passed,
            "failed": failed,
            "skipped": skipped,
            "executed": executed,
        },
        "gate": {"ok": gate_ok, "reasons": [] if gate_ok else ["synthetic_failure"]},
    }


def make_release_entries():
    entries = []
    for step_id in acceptance.PLAN_STEPS["full"]:
        step = acceptance.STEP_BY_ID[step_id]
        if step["kind"] == "xcodebuild-build":
            entries.append(make_entry(step_id, executed=1, passed=1))
        else:
            entries.append(make_entry(step_id, executed=3, passed=3))
    return entries


class SummarizeFailClosedTests(unittest.TestCase):
    def assert_reason(self, summary, prefix):
        self.assertFalse(summary["gatePassed"], summary)
        self.assertTrue(any(reason.startswith(prefix) for reason in summary["gateReasons"]), summary)

    def test_valid_subset_passes_subset_but_not_release_gate(self):
        entries = [make_entry("core"), make_entry("build")]
        summary = acceptance.summarize(entries, ["core", "build"], scope="subset")
        self.assertTrue(summary["gatePassed"])
        self.assertTrue(summary["subsetPassed"])
        self.assertFalse(summary["releaseGatePassed"])
        self.assertIn("scope_not_full_release:subset", summary["releaseGateReasons"])

    def test_rejects_empty_plan(self):
        summary = acceptance.summarize([], [])
        self.assertEqual(summary["planned"], 0)
        self.assert_reason(summary, "empty_plan")
        self.assertFalse(summary["releaseGatePassed"])

        summary_none = acceptance.summarize([], None)
        self.assert_reason(summary_none, "empty_plan")

    def test_rejects_missing_result_entry(self):
        entries = [make_entry("core")]
        summary = acceptance.summarize(entries, ["core", "build"])
        self.assert_reason(summary, "missing_result:build")
        self.assertEqual(summary["planned"], 2)
        self.assertEqual(summary["passed"], 1)
        self.assertFalse(summary["releaseGatePassed"])

    def test_rejects_duplicate_result_entry(self):
        entries = [make_entry("core"), make_entry("core")]
        summary = acceptance.summarize(entries, ["core"])
        self.assert_reason(summary, "duplicate_result:core")
        self.assertTrue(any("duplicate_result:core" in r for r in summary["gateReasons"]))

        duplicate_out_of_scope = [make_entry("core"), make_entry("core"), make_entry("build")]
        summary_out = acceptance.summarize(duplicate_out_of_scope, ["build"])
        self.assert_reason(summary_out, "duplicate_result:core")

    def test_rejects_duplicate_selected_id(self):
        entries = [make_entry("core")]
        summary = acceptance.summarize(entries, ["core", "core"])
        self.assert_reason(summary, "duplicate_selected:core")

    def test_rejects_required_not_executed_or_not_run(self):
        entries = [make_entry("core", executed=0, passed=1)]
        summary = acceptance.summarize(entries, ["core"])
        self.assert_reason(summary, "required_not_executed:core")
        self.assertTrue(any(r == "not_executed:core" for r in summary["gateReasons"]))

        entries_not_run = [make_entry("ui_room_external", status="not_run", gate_ok=False, executed=0, passed=0)]
        summary_not_run = acceptance.summarize(entries_not_run, ["ui_room_external"])
        self.assert_reason(summary_not_run, "required_not_passed:ui_room_external")
        self.assertTrue(any(r == "required_not_executed:ui_room_external" for r in summary_not_run["gateReasons"]))

        entries_zero = [make_entry("core", executed=1, passed=0, failed=0)]
        summary_zero = acceptance.summarize(entries_zero, ["core"])
        self.assert_reason(summary_zero, "zero_passed:core")

    def test_rejects_required_gate_failure_claimed_passed(self):
        entries = [make_entry("core", gate_ok=False, executed=3, passed=3)]
        summary = acceptance.summarize(entries, ["core"])
        self.assert_reason(summary, "gate_not_ok:core")

    def test_full_release_requires_complete_explicit_release_scope(self):
        entries = make_release_entries()
        release_ids = acceptance.PLAN_STEPS["full"]
        summary = acceptance.summarize(entries, release_ids, scope="full_release")
        self.assertTrue(summary["gatePassed"])
        self.assertTrue(summary["subsetPassed"])
        self.assertTrue(summary["releaseGatePassed"])
        self.assertEqual(summary["releaseGateReasons"], [])

        # 同一份全通过结果，如果不是 full_release 范围，只能算子集/夜间本地通过。
        nightly_ids = acceptance.PLAN_STEPS["nightly"]
        nightly_entries = [e for e in entries if e["id"] in nightly_ids]
        nightly = acceptance.summarize(nightly_entries, nightly_ids, scope="nightly_local")
        self.assertTrue(nightly["gatePassed"])
        self.assertTrue(nightly["subsetPassed"])
        self.assertFalse(nightly["releaseGatePassed"])
        self.assertIn("scope_not_full_release:nightly_local", nightly["releaseGateReasons"])

        # 缺少任一发布必测步骤（如 ui_room_external 或全量 UI）都不能算完整发版通过。
        for required_step in ("ui_room_external", "ui_full"):
            trimmed = [e for e in entries if e["id"] != required_step]
            trimmed_ids = [i for i in release_ids if i != required_step]
            summary_trimmed = acceptance.summarize(trimmed, trimmed_ids, scope="full_release")
            self.assertTrue(summary_trimmed["gatePassed"])
            self.assertFalse(summary_trimmed["releaseGatePassed"])
            self.assertIn(f"missing_release_step:{required_step}", summary_trimmed["releaseGateReasons"])

        # 以 --steps 覆盖选择时范围强制为 subset，即使恰好选齐 full 步骤也不能冒充发版通过。
        self.assertEqual(acceptance.scope_for_plan("full", steps_override=True), "subset")
        self.assertEqual(acceptance.scope_for_plan("full", steps_override=False), "full_release")
        self.assertEqual(acceptance.scope_for_plan("nightly", steps_override=False), "nightly_local")
        self.assertEqual(acceptance.scope_for_plan("acceptance", steps_override=False), "subset")

    def test_full_release_fails_if_any_step_missing_or_duplicated(self):
        entries = make_release_entries()
        release_ids = acceptance.PLAN_STEPS["full"]
        missing = entries[:-1]
        summary_missing = acceptance.summarize(missing, release_ids, scope="full_release")
        self.assertFalse(summary_missing["gatePassed"])
        self.assertFalse(summary_missing["releaseGatePassed"])
        self.assertTrue(any(r.startswith("missing_result:") for r in summary_missing["gateReasons"]))

        duplicated = copy.deepcopy(entries) + [copy.deepcopy(entries[0])]
        summary_dup = acceptance.summarize(duplicated, release_ids, scope="full_release")
        self.assertFalse(summary_dup["gatePassed"])
        self.assertFalse(summary_dup["releaseGatePassed"])
        self.assertTrue(any(r.startswith("duplicate_result:") for r in summary_dup["gateReasons"]))

    def test_nightly_and_full_remove_superset_duplicates_and_fold_multiplayer_into_ui_full(self):
        subset_of_unit_app = {"unit_critical", "unit_extended", "integration_local"}
        subset_of_ui_full = {"ui_smoke", "ui_language_orientation", "ui_minor_sports"}
        subset_of_visual_full = {"visual_smoke"}
        duplicates = subset_of_unit_app | subset_of_ui_full | subset_of_visual_full
        for plan_name in ("nightly", "full"):
            plan = acceptance.PLAN_STEPS[plan_name]
            self.assertFalse(set(plan) & duplicates, f"{plan_name} still has duplicate subsets: {plan}")
            self.assertTrue({"core", "build", "unit_app", "ui_full", "visual_full"} <= set(plan))
            self.assertNotIn("multi_player_release", plan)
            self.assertEqual(len(plan), len(set(plan)), f"{plan_name} has duplicate step ids")
        self.assertNotIn("ui_room_external", acceptance.PLAN_STEPS["nightly"])
        self.assertIn("ui_room_external", acceptance.PLAN_STEPS["full"])
        self.assertNotIn("multi_player_release", acceptance.STEP_BY_ID)
        # 多人计分 3 条用例必须在默认 jifen scheme 的 ui_full 中实际执行（不被 SkippedTests 排除）。
        from pathlib import Path
        import xml.etree.ElementTree as ET
        root_dir = Path(__file__).resolve().parents[1]
        scheme_root = ET.parse(root_dir / "jifen.xcodeproj/xcshareddata/xcschemes/jifen.xcscheme").getroot()
        skipped = {t.attrib["Identifier"] for t in scheme_root.findall(".//SkippedTests/Test")}
        self.assertNotIn("MultiScoreRegressionUITests", skipped)
        source = (root_dir / "jifenUITests/MultiScoreRegressionUITests.swift").read_text()
        for case in ("testMultiScoreFirstTouch", "testMultiScorePaging", "testMultiScoreDoubleExit"):
            self.assertIn(f"func {case}(", source)

    def test_all_plans_reference_known_steps(self):
        for plan_name, steps in acceptance.PLAN_STEPS.items():
            for step_id in steps:
                self.assertIn(step_id, acceptance.STEP_BY_ID, f"{plan_name} references unknown {step_id}")
        self.assertEqual(set(acceptance.STEP_BY_ID), {step["id"] for step in acceptance.STEPS})


if __name__ == "__main__":
    unittest.main()