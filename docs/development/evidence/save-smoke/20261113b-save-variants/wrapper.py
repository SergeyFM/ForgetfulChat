#!/usr/bin/env python3
"""No-source-edit wrapper for the 20261113b-save-variants SAVE run.

Loads the unchanged scripts/save-smoke.py as a module, redirects its
module-level RECEIPTS global to the new evidence directory, and drives the
existing run_scenario() loop over the scenario IDs given on the command
line (validated against the canonical set, run in the given order).
Receipts that already exist are skipped, never rerun or rewritten.
"""
import importlib.util
import json
import plistlib
import platform
import sys
import tempfile
from datetime import datetime
from pathlib import Path

ROOT = Path("HOSTHOME/Documents/ForgetfulChat")
NEW_DIR = ROOT / "docs/development/evidence/save-smoke/20261113b-save-variants"
PROTECTED_DIR = ROOT / "docs/development/evidence/save-smoke/20261113-save-variants"
SCRIPT = ROOT / "scripts/save-smoke.py"


def load_module():
    spec = importlib.util.spec_from_file_location("save_smoke", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def protected_hashes(mod):
    return {p.name: mod.sha256_file(p) for p in sorted(PROTECTED_DIR.glob("*.json"))}


def main(argv):
    mod = load_module()
    wanted = argv[1:]
    if not wanted or len(set(wanted)) != len(wanted):
        raise SystemExit("usage: wrapper.py SCENARIO_ID [SCENARIO_ID ...]")
    known = {item["id"] for item in mod.SCENARIOS}
    unknown = [w for w in wanted if w not in known]
    if unknown:
        raise SystemExit(f"unknown scenario IDs: {unknown}")

    protected_before = protected_hashes(mod)
    script_before = mod.sha256_file(SCRIPT)

    NEW_DIR.mkdir(mode=0o700, parents=True, exist_ok=True)
    mod.RECEIPTS = NEW_DIR

    expected_names = {f"{item['id']}.json" for item in mod.SCENARIOS}
    unexpected = sorted({p.name for p in NEW_DIR.glob("*.json")} - expected_names)
    if unexpected:
        raise mod.ScenarioError(f"Unexpected JSON in new directory: {unexpected}")

    gui, mock = mod.load_helpers()
    prior_refs = mod.prior_receipt_refs()
    info = plistlib.loads((mod.CANDIDATE_BUNDLE / "Contents/Info.plist").read_bytes())
    os_info = {
        "os_name": platform.system(),
        "os_version": platform.mac_ver()[0],
        "app_version": info.get("CFBundleShortVersionString"),
        "host_timezone": datetime.now().astimezone().tzname(),
        "test_scope": "synthetic loopback fixtures and isolated temporary homes",
    }
    baseline_crashes = mod.crash_inventory()

    results = []
    with tempfile.TemporaryDirectory(prefix="save-smoke-driver-") as driver_tmp:
        driver = mod.build_driver(Path(driver_tmp))
        preflight = mod.driver_preflight(driver)
        print(json.dumps({"driver": str(driver), "driver_preflight": preflight},
                         sort_keys=True), flush=True)
        ordered = [s for w in wanted for s in mod.SCENARIOS if s["id"] == w]
        for scenario in ordered:
            path = NEW_DIR / f"{scenario['id']}.json"
            if path.is_file():
                json.loads(path.read_text(encoding="utf-8"))
                results.append({"scenario": scenario["id"], "skipped": True,
                                "reason": "receipt already exists"})
                continue
            outcome = mod.run_scenario(scenario, driver, gui, mock,
                                       prior_refs, os_info, baseline_crashes)
            results.append(outcome)
            print(json.dumps(outcome, sort_keys=True), flush=True)
            if not outcome.get("skipped") and not (NEW_DIR / f"{scenario['id']}.json").is_file():
                raise mod.ScenarioError(
                    f"Scenario receipt was not written: {scenario['id']}")

    protected_after = protected_hashes(mod)
    script_after = mod.sha256_file(SCRIPT)

    directory_state = {}
    for item in mod.SCENARIOS:
        path = NEW_DIR / f"{item['id']}.json"
        if path.is_file():
            document = json.loads(path.read_text(encoding="utf-8"))
            directory_state[item["id"]] = {
                "receipt": path.name,
                "status": document["verdict"]["status"],
                "reason": document["verdict"].get("reason"),
                "sha256": mod.sha256_file(path),
            }
        else:
            directory_state[item["id"]] = {"receipt": None, "status": "not_yet_run"}

    summary = {
        "schema": "forgetfulchat-save-variants-run-summary-v1",
        "generated_utc": mod.utc_now(),
        "new_evidence_directory": NEW_DIR.relative_to(ROOT).as_posix(),
        "protected_receipt_directory": PROTECTED_DIR.relative_to(ROOT).as_posix(),
        "protected_receipts": {
            "before": protected_before,
            "after": protected_after,
            "byte_identical": protected_before == protected_after,
        },
        "save_smoke_script": {
            "before": script_before,
            "after": script_after,
            "byte_identical": script_before == script_after,
            "expected": "96c09e8b678618bac4b278fcf9bf5b953e82a350f3c7f67346772470df5d80ed",
        },
        "scenarios_requested": wanted,
        "results": results,
        "directory_state_all_seven": directory_state,
        "app_processes_after_all": mod.app_pids(gui),
        "crash_reports_before": len(baseline_crashes),
        "crash_reports_after": len(mod.crash_inventory()),
        "new_crash_reports_after_all": sorted(
            set(mod.crash_inventory()) - set(baseline_crashes)),
    }
    summary_path = NEW_DIR / "run-summary.json"
    with summary_path.open("w", encoding="utf-8") as stream:
        json.dump(summary, stream, indent=2, sort_keys=True)
        stream.write("\n")
    print(json.dumps({"run_summary": summary_path.name,
                      "state": {k: v["status"] for k, v in directory_state.items()}},
                     sort_keys=True), flush=True)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main(sys.argv))
    except Exception as exc:
        print(json.dumps({"fatal": f"{type(exc).__name__}: {exc}"}, sort_keys=True),
              file=sys.stderr, flush=True)
        raise SystemExit(2)
