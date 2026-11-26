#!/usr/bin/env python3
"""Run one evidence-only save-panel probe against the pinned release candidate.

This script imports scripts/save-smoke.py unchanged for its reviewed constants and
helpers. It creates only the three assigned evidence artifacts and uses disposable
home/scratch directories plus the loopback mock; it never runs a legacy scenario.
"""
from __future__ import annotations

import fcntl
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile
import time
from contextlib import ExitStack

ASSIGNMENT_ID = "t-save-panel-probe-20261114a"
EVIDENCE = Path(__file__).resolve().parent
ROOT = EVIDENCE.parents[4]
RECEIPT_PATH = EVIDENCE / "probe-panel-20261114a.json"
AX_DUMP_PATH = EVIDENCE / "ax-dump-panel-20261114a.txt"
PROBE2_PATH = ROOT / "docs/development/evidence/save-smoke/20261113-save-diagnosis/probe-2.json"
EXPECTED_ZIP_SHA256 = "d4614f46ee58646733d4195216eaa742f7ed57c074f115a432de137f97372e78"


def load_save_smoke():
    """Import the established smoke module without modifying or copying it."""
    source = ROOT / "scripts" / "save-smoke.py"
    spec = importlib.util.spec_from_file_location("savesmoke_panel_probe", source)
    if spec is None or spec.loader is None:
        raise RuntimeError("Could not load the existing save-smoke module.")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def decode_output(value):
    """Return captured subprocess output as text without truncating it."""
    if value is None:
        return ""
    if isinstance(value, bytes):
        return value.decode("utf-8", errors="replace")
    return str(value)


def sanitize_full(value, roots, synthetic=()):
    """Redact temporary paths and synthetic canaries while preserving full output."""
    text = decode_output(value)
    for root in sorted((str(p) for p in roots if p), key=len, reverse=True):
        text = text.replace(root, "[TEMP]")
    for item in synthetic:
        if item:
            text = text.replace(item, "[REDACTED-SYNTHETIC]")
    return text


def sha256_file(path):
    """Measure a file's SHA-256 digest using the shared project helper."""
    return SMOKE.sha256_file(Path(path))


def find_values(document, wanted_key):
    """Collect exact matching fields from a parsed evidence document."""
    values = []
    def visit(value, location="$ "):
        if isinstance(value, dict):
            for key, child in value.items():
                next_location = f"{location}.{key}"
                if key == wanted_key:
                    values.append({"location": next_location, "value": child})
                visit(child, next_location)
        elif isinstance(value, list):
            for index, child in enumerate(value):
                visit(child, f"{location}[{index}]")
    visit(document)
    return values


def protected_manifest(smoke):
    """Hash all protected source, release, specification, and evidence files."""
    candidates = {
        smoke.DRIVER_SOURCE,
        smoke.MOCK_SOURCE,
        ROOT / "scripts/save-smoke.py",
        ROOT / "scripts/gui-smoke.py",
        ROOT / "scripts/fixtures/gui-smoke-settings.json",
        ROOT / "docs/SPEC.md",
        ROOT / "docs/requirements.json",
    }
    evidence_root = ROOT / "docs/development/evidence"
    if evidence_root.is_dir():
        for path in evidence_root.rglob("*"):
            if EVIDENCE == path or EVIDENCE in path.parents:
                continue
            if path.is_file() or path.is_symlink():
                candidates.add(path)
    release_root = ROOT / "release"
    if smoke.CANDIDATE_BUNDLE.exists():
        for path in smoke.CANDIDATE_BUNDLE.rglob("*"):
            if path.is_file() or path.is_symlink():
                candidates.add(path)
    if release_root.is_dir():
        for path in release_root.rglob("*.zip"):
            if path.is_file() or path.is_symlink():
                candidates.add(path)
    docs_root = ROOT / "docs"
    if docs_root.is_dir():
        for path in docs_root.rglob("*"):
            name = path.name.lower()
            if path.is_file() and ("matrix" in name or "state-01" in name or "state-02" in name):
                candidates.add(path)
    rows = []
    for path in sorted(candidates, key=lambda item: item.as_posix()):
        relative = path.relative_to(ROOT).as_posix()
        try:
            if path.is_symlink():
                target = os.readlink(path)
                rows.append({"path": relative, "kind": "symlink", "size_bytes": len(target.encode()),
                             "sha256": hashlib.sha256(target.encode()).hexdigest()})
            elif path.is_file():
                rows.append({"path": relative, "kind": "file", "size_bytes": path.stat().st_size,
                             "sha256": sha256_file(path)})
        except OSError as error:
            rows.append({"path": relative, "kind": "unreadable", "error": type(error).__name__})
    canonical = json.dumps(rows, sort_keys=True, separators=(",", ":")).encode()
    return {"entry_count": len(rows), "manifest_sha256": hashlib.sha256(canonical).hexdigest(),
            "entries": rows}


def snapshot_delta(before, after):
    """Compare protected manifests and list every addition, removal, or change."""
    old = {row["path"]: row for row in before.get("entries", [])}
    new = {row["path"]: row for row in after.get("entries", [])}
    return {
        "added": sorted(new.keys() - old.keys()),
        "removed": sorted(old.keys() - new.keys()),
        "changed": sorted(key for key in old.keys() & new.keys() if old[key] != new[key]),
    }


def recursive_expected_hashes(path):
    """Read expected_sha256 records from the prior pure-evidence JSON."""
    if not path.is_file():
        return {"available": False, "path": path.relative_to(ROOT).as_posix(), "records": []}
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        return {"available": False, "path": path.relative_to(ROOT).as_posix(),
                "error": type(error).__name__, "records": []}
    return {"available": True, "path": path.relative_to(ROOT).as_posix(),
            "records": find_values(document, "expected_sha256")}


def invoke_driver(smoke, driver, pid, operation, command, work, home, synthetic=()):
    """Call the shared driver helper once and preserve its complete captured output."""
    captured = {}
    original_run = smoke.subprocess.run

    def capture_run(*args, **kwargs):
        try:
            result = original_run(*args, **kwargs)
        except subprocess.TimeoutExpired as error:
            captured.update({"exit_code": None, "stdout": decode_output(error.stdout),
                             "stderr": decode_output(error.stderr), "timed_out": True})
            raise
        captured.update({"exit_code": result.returncode, "stdout": decode_output(result.stdout),
                         "stderr": decode_output(result.stderr), "timed_out": False})
        return result

    smoke.subprocess.run = capture_run
    helper_error = None
    try:
        helper_result = smoke.call_driver(driver, pid, operation, command,
                                          work=work, home=home, synthetic=synthetic)
    except Exception as error:  # The shared helper raises on any non-zero driver exit.
        helper_error = f"{type(error).__name__}: {error}"
        helper_result = None
    finally:
        smoke.subprocess.run = original_run

    roots = [work, home, Path.home(), ROOT]
    stdout = sanitize_full(captured.get("stdout", ""), roots, synthetic)
    stderr = sanitize_full(captured.get("stderr", ""), roots, synthetic)
    return {
        "operation": operation,
        "command_shape": ["<compiled privacy-driver>", *[str(item) for item in command]],
        "exit_code": captured.get("exit_code"),
        "stdout": stdout,
        "stderr": stderr,
        "timed_out": captured.get("timed_out", False),
        "helper_error": helper_error,
        "helper_returned": helper_result is not None,
    }


def invoke_preflight(smoke, driver):
    """Call the shared GUI preflight once and retain full stdout and stderr."""
    captured = {}
    original_run = smoke.subprocess.run

    def capture_run(*args, **kwargs):
        try:
            result = original_run(*args, **kwargs)
        except subprocess.TimeoutExpired as error:
            captured.update({"exit_code": None, "stdout": decode_output(error.stdout),
                             "stderr": decode_output(error.stderr), "timed_out": True})
            raise
        captured.update({"exit_code": result.returncode, "stdout": decode_output(result.stdout),
                         "stderr": decode_output(result.stderr), "timed_out": False})
        return result

    smoke.subprocess.run = capture_run
    error_text = None
    result = None
    try:
        result = smoke.driver_preflight(driver)
    except Exception as error:
        error_text = f"{type(error).__name__}: {error}"
    finally:
        smoke.subprocess.run = original_run
    return {"helper_result": result, "error": error_text,
            "exit_code": captured.get("exit_code"),
            "stdout": sanitize_full(captured.get("stdout", ""), [ROOT]),
            "stderr": sanitize_full(captured.get("stderr", ""), [ROOT]),
            "timed_out": captured.get("timed_out", False)}


def invoke_support_path(driver, env, expected, work, home):
    """Verify the driver's Foundation support directory points into the fixture home."""
    result = subprocess.run([str(driver), "support-path"], env=env, capture_output=True,
                           text=True, check=False, timeout=15)
    return {
        "command_shape": ["<compiled privacy-driver>", "support-path"],
        "exit_code": result.returncode,
        "stdout": sanitize_full(result.stdout, [work, home, ROOT]),
        "stderr": sanitize_full(result.stderr, [work, home, ROOT]),
        "expected_output": sanitize_full(expected, [work, home, ROOT]),
        "verified": result.returncode == 0 and result.stdout.strip() == expected,
    }


def sample_journal(smoke, journal, work):
    """Take one metadata-only mock journal sample without reading payload bodies."""
    is_file = journal.is_file()
    size = journal.stat().st_size if is_file else None
    return {"journal_is_file": is_file, "size_bytes": size,
            "route_summary": smoke.route_summary(journal),
            "journal_path": "[WORK]/mock-metadata.log"}


def terminate_and_poll(proc, name, timeout=8):
    """Send SIGTERM to one owned process and record the bounded poll result."""
    if proc is None:
        return {"process": name, "started": False, "signal": None, "poll": None}
    before = proc.poll()
    signal_result = "already_exited" if before is not None else "sent"
    signal_error = None
    if before is None:
        try:
            os.kill(proc.pid, signal.SIGTERM)
        except ProcessLookupError:
            signal_result = "process_missing_at_signal"
        except OSError as error:
            signal_result = "signal_error"
            signal_error = f"{type(error).__name__}: {error}"
    try:
        return_code = proc.wait(timeout=timeout)
        timed_out = False
    except subprocess.TimeoutExpired:
        return_code = proc.poll()
        timed_out = True
    return {"process": name, "started": True, "pid": proc.pid,
            "signal": "SIGTERM", "signal_result": signal_result,
            "signal_error": signal_error, "poll_before": before,
            "return_code": return_code, "timed_out": timed_out,
            "poll_after": proc.poll()}


def launch_record_template():
    """Create the prelaunch/launch record before any candidate process exists."""
    return {"candidate_launch_attempts": 0, "candidate_launches": 0,
            "candidate_pid": None, "flock": {"attempted": False, "acquired": False},
            "app_pids_empty_check": {"initial": None, "under_lock": None,
                                      "immediately_before_launch": None},
            "prelaunch_pin_gate": None, "stop_reason": None}


def main():
    """Collect one bounded diagnostic run, tear it down, and write its JSON receipt."""
    if len(sys.argv) != 2:
        print("usage: probe-panel.py <py_compile_exit_code>", file=sys.stderr)
        return 64
    try:
        py_compile_exit = int(sys.argv[1])
    except ValueError:
        print("py_compile exit code must be an integer", file=sys.stderr)
        return 64

    smoke = load_save_smoke()
    gui, mock_module = smoke.load_helpers()
    started_utc = smoke.utc_now()
    document = {
        "schema": "forgetfulchat-save-panel-probe-v1",
        "assignment_id": ASSIGNMENT_ID,
        "started_utc": started_utc,
        "finished_utc": None,
        "script": {"path": "docs/development/evidence/save-smoke/20261113b-panel-probe/probe-panel.py",
                   "sha256": sha256_file(__file__), "py_compile": {
                       "command": ["python3", "-m", "py_compile", "probe-panel.py"],
                       "exit_code": py_compile_exit}},
        "hashes": {},
        "setup": {},
        "launch": launch_record_template(),
        "driver_steps": [],
        "ax_dump": None,
        "panel_press": {"attempt_count": 0, "record": None},
        "journal_samples": {"immediately_after_press_pre_teardown": None,
                             "after_process_teardown": None,
                             "final_mock_route_summary": None,
                             "comparison": None},
        "teardown": {"app": None, "mock": None, "app_pids_after": None,
                     "crash_inventory_before": None, "crash_inventory_after": None,
                     "new_crash_reports": None, "temporary_paths": None},
        "files_written": [],
        "read_only_checks": {"protected_set_before": None,
                             "protected_set_after": None, "delta": None,
                             "unchanged": None},
        "outcome": "partial",
        "findings": [],
        "errors": [],
        "scenario_reruns": 0,
    }
    doc = document
    baseline = protected_manifest(smoke)
    doc["read_only_checks"]["protected_set_before"] = baseline

    source_hashes = {}
    for label, path in (("candidate_binary", smoke.CANDIDATE_BINARY),
                        ("driver_source", smoke.DRIVER_SOURCE),
                        ("save_smoke_source", ROOT / "scripts/save-smoke.py"),
                        ("mock_server_source", smoke.MOCK_SOURCE)):
        try:
            source_hashes[label] = {"path": path.relative_to(ROOT).as_posix(),
                                    "sha256": sha256_file(path)}
        except OSError as error:
            source_hashes[label] = {"path": path.relative_to(ROOT).as_posix(),
                                    "sha256": None, "error": f"{type(error).__name__}: {error}"}
    stale_hashes = recursive_expected_hashes(PROBE2_PATH)
    candidate_hash = source_hashes["candidate_binary"]["sha256"]
    driver_hash = source_hashes["driver_source"]["sha256"]
    source_pin = smoke.EXPECTED_DRIVER_SHA256
    stale_values = [item.get("value") for item in stale_hashes.get("records", [])
                    if isinstance(item.get("value"), str)]
    disk_vs_source = driver_hash == source_pin
    disk_vs_stale = driver_hash in stale_values
    if disk_vs_source and not disk_vs_stale:
        resolution = ("Disk driver matches scripts/save-smoke.py EXPECTED_DRIVER_SHA256; "
                      "the differing expected_sha256 record in probe-2.json is stale/mistyped.")
        doc["findings"].append(resolution)
    elif disk_vs_source and disk_vs_stale:
        resolution = "Disk driver matches both the source pin and a recorded probe-2 expected hash."
    elif not disk_vs_source and disk_vs_stale:
        resolution = "Disk driver matches probe-2 record but not current source pin; source-pin mismatch recorded."
        doc["findings"].append(resolution)
    else:
        resolution = "Disk driver matches neither recorded comparison value; both mismatches are findings."
        doc["findings"].append(resolution)
    doc["hashes"] = {
        **source_hashes,
        "driver_source_pin": source_pin,
        "driver_vs_source_pin": disk_vs_source,
        "probe_2_expected_sha256_records": stale_hashes,
        "driver_vs_probe_2_records": disk_vs_stale,
        "driver_pin_resolution": resolution,
        "candidate_source_pin": smoke.EXPECTED_CANDIDATE_SHA256,
        "candidate_vs_source_pin": candidate_hash == smoke.EXPECTED_CANDIDATE_SHA256,
        "candidate_zip_expected_sha256": EXPECTED_ZIP_SHA256,
        "candidate_zip_files": [],
    }
    zip_paths = sorted((ROOT / "release").rglob("*.zip")) if (ROOT / "release").is_dir() else []
    for path in zip_paths:
        if path.is_file():
            doc["hashes"]["candidate_zip_files"].append({
                "path": path.relative_to(ROOT).as_posix(), "sha256": sha256_file(path),
                "matches_expected_pin": sha256_file(path) == EXPECTED_ZIP_SHA256,
            })

    doc["launch"]["prelaunch_pin_gate"] = {
        "candidate_measured_sha256": candidate_hash,
        "candidate_expected_sha256": smoke.EXPECTED_CANDIDATE_SHA256,
        "candidate_match": candidate_hash == smoke.EXPECTED_CANDIDATE_SHA256,
        "py_compile_exit_code": py_compile_exit,
        "allowed_to_launch": candidate_hash == smoke.EXPECTED_CANDIDATE_SHA256 and py_compile_exit == 0,
    }

    temp_state = {"work": None, "home": None, "scratch": None,
                  "work_removed": None, "home_removed": None, "scratch_removed": None}
    app_proc = None
    mock_proc = None
    stack = None
    lock_fd = None
    journal = None
    home = None
    scratch = None
    work = None
    gui_error = None
    try:
        # The disposable tree is outside the repository; the app sees only its temporary home.
        with tempfile.TemporaryDirectory(prefix="save-panel-probe-") as temporary:
            work = Path(temporary)
            home = work / "home"
            scratch = work / "scratch"
            home.mkdir(mode=0o700)
            (home / "tmp").mkdir(mode=0o700)
            (home / "Library" / "Application Support" / "ForgetfulChat").mkdir(
                mode=0o700, parents=True)
            (home / "Saves").mkdir(mode=0o700)
            scratch.mkdir(mode=0o700)
            temp_state.update({"work": "[WORK]", "home": "[WORK]/home", "scratch": "[WORK]/scratch"})
            app_env = os.environ.copy()
            app_env.update({"HOME": str(home), "CFFIXED_USER_HOME": str(home),
                            "TMPDIR": str(home / "tmp")})
            journal = work / "mock-metadata.log"

            console = {"uid": os.getuid(), "console_uid": None, "matches": False,
                       "require_console_passed": False, "error": None}
            try:
                console_uid = Path("/dev/console").stat().st_uid
                console.update({"console_uid": console_uid, "matches": os.getuid() != 0 and console_uid == os.getuid()})
            except OSError as error:
                console["error"] = f"{type(error).__name__}: {error}"
            try:
                gui.require_console()
                console["require_console_passed"] = True
            except Exception as error:
                console["error"] = f"{type(error).__name__}: {error}"
            initial_pids = smoke.app_pids(gui)
            doc["launch"]["app_pids_empty_check"]["initial"] = {
                "pids": initial_pids, "empty": not initial_pids}
            doc["setup"]["console"] = console
            doc["teardown"]["crash_inventory_before"] = smoke.crash_inventory()

            candidate_ok = candidate_hash == smoke.EXPECTED_CANDIDATE_SHA256
            pycompile_ok = py_compile_exit == 0
            if not candidate_ok:
                doc["launch"]["stop_reason"] = "candidate_pin_mismatch"
                doc["outcome"] = "blocked"
                doc["findings"].append("Candidate binary hash did not match the source pin; no candidate launch attempted.")
            elif not console["require_console_passed"] or initial_pids:
                doc["launch"]["stop_reason"] = "console_or_existing_app_gate"
                doc["outcome"] = "blocked"
                doc["findings"].append("Console-account or existing-app prelaunch gate failed; no candidate launch attempted.")
            elif not pycompile_ok:
                doc["launch"]["stop_reason"] = "probe_py_compile_failed"
                doc["outcome"] = "blocked"
                doc["findings"].append("Probe script py_compile did not exit zero; no candidate launch attempted.")
            else:
                driver = smoke.build_driver(scratch)
                doc["setup"]["driver_binary"] = {"built_in_scratch": True,
                                                   "source_sha256": driver_hash,
                                                   "preflight": invoke_preflight(smoke, driver)}
                doc["setup"]["driver_preflight_passed"] = (
                    doc["setup"]["driver_binary"]["preflight"]["exit_code"] == 0)
                support_expected = str(home / "Library" / "Application Support")
                support = invoke_support_path(driver, app_env, support_expected, work, home)
                doc["setup"]["support_path"] = support
                doc["setup"]["temporary_support_path_verified"] = support["verified"]
                if not doc["setup"]["driver_preflight_passed"]:
                    doc["launch"]["stop_reason"] = "driver_preflight_failed"
                    doc["outcome"] = "blocked"
                elif not support["verified"]:
                    doc["launch"]["stop_reason"] = "temporary_support_path_unverified"
                    doc["outcome"] = "blocked"
                else:
                    lock_path = Path(tempfile.gettempdir()) / "forgetfulchat-gui-smoke.lock"
                    doc["launch"]["flock"].update({"attempted": True,
                        "path": "[TMP]/forgetfulchat-gui-smoke.lock", "exclusive_nonblocking": True})
                    try:
                        lock_fd = os.open(lock_path, os.O_CREAT | os.O_RDWR, 0o600)
                        fcntl.flock(lock_fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                        doc["launch"]["flock"].update({"acquired": True, "exit": 0})
                    except (BlockingIOError, OSError) as error:
                        doc["launch"]["flock"].update({"acquired": False,
                            "error": f"{type(error).__name__}: {error}"})
                        doc["launch"]["stop_reason"] = "flock_not_acquired"
                        doc["outcome"] = "blocked"

                    if doc["launch"]["flock"]["acquired"]:
                        under_lock = smoke.app_pids(gui)
                        doc["launch"]["app_pids_empty_check"]["under_lock"] = {
                            "pids": under_lock, "empty": not under_lock}
                        if under_lock:
                            doc["launch"]["stop_reason"] = "app_already_running_under_lock"
                            doc["outcome"] = "blocked"
                        else:
                            stack = ExitStack()
                            try:
                                mock_stdout = work / "mock.stdout"
                                mock_proc = stack.enter_context(gui.owned_process(
                                    [sys.executable, str(smoke.MOCK_SOURCE), "--port", "0",
                                     "--log-file", str(journal)], mock_stdout))
                                doc["setup"]["mock"] = {"launches": 1, "bind_host": "127.0.0.1"}
                                port = gui.mock_port(mock_proc, mock_stdout)
                                doc["setup"]["mock"]["port"] = port
                                config_path = home / "Library" / "Application Support" / "ForgetfulChat" / "config.json"
                                config_path.write_bytes(gui.fixture(port))
                                config_path.chmod(0o600)
                                doc["setup"]["fixture"] = {"written_to_temporary_home": True,
                                    "mode": "0o600", "sha256": sha256_file(config_path)}
                                current_pids = smoke.app_pids(gui)
                                doc["launch"]["app_pids_empty_check"]["immediately_before_launch"] = {
                                    "pids": current_pids, "empty": not current_pids}
                                if current_pids:
                                    doc["launch"]["stop_reason"] = "app_already_running_before_launch"
                                    doc["outcome"] = "blocked"
                                else:
                                    # Measure the candidate one final time under the lock before its only launch.
                                    final_hash = sha256_file(smoke.CANDIDATE_BINARY)
                                    doc["launch"]["prelaunch_pin_gate"]["final_measured_sha256"] = final_hash
                                    doc["launch"]["prelaunch_pin_gate"]["final_match"] = (
                                        final_hash == smoke.EXPECTED_CANDIDATE_SHA256)
                                    if final_hash != smoke.EXPECTED_CANDIDATE_SHA256:
                                        doc["launch"]["stop_reason"] = "candidate_pin_changed_before_launch"
                                        doc["outcome"] = "blocked"
                                    else:
                                        doc["launch"]["candidate_launch_attempts"] = 1
                                        app_proc = stack.enter_context(gui.owned_process(
                                            [str(smoke.CANDIDATE_BINARY)], work / "app.stdout", env=app_env))
                                        doc["launch"].update({"candidate_launches": 1,
                                            "candidate_pid": app_proc.pid,
                                            "candidate_command_shape": ["<pinned candidate binary>"],
                                            "candidate_stdout_path": "[WORK]/app.stdout",
                                            "stop_reason": None})
                                        doc["outcome"] = "partial"
                                        pid = str(app_proc.pid)
                                        step_specs = [
                                            ("submit_synthetic_chat", ["fill", pid, "PRIVACY_SAVE_PROBE"], ("PRIVACY_SAVE_PROBE",)),
                                            ("send_synthetic_chat", ["press", pid, "Send"], ()),
                                            ("wait_for_synthetic_assistant", ["wait-text", pid, smoke.ASSISTANT_CANARY, "20"], (smoke.ASSISTANT_CANARY,)),
                                            ("open_file_save_panel", ["press", pid, "Save file-NEXT.txt"], ()),
                                            ("navigate_save_panel_to_fixture", ["panel-goto", pid, str(home / "Saves")], ()),
                                            ("set_save_panel_filename", ["panel-name", pid, "probe-panel3.txt"], ()),
                                        ]
                                        for number, (operation, command, synthetic) in enumerate(step_specs, 1):
                                            entry = invoke_driver(smoke, driver, pid, operation, command,
                                                                  work, home, synthetic)
                                            entry["step"] = number
                                            doc["driver_steps"].append(entry)
                                            if entry["exit_code"] != 0:
                                                doc["launch"]["stop_reason"] = f"driver_step_{number}_failed_before_press"
                                                break
                                        else:
                                            dump_command = [str(driver), "dump", pid, str(AX_DUMP_PATH)]
                                            timed_out = False
                                            try:
                                                dump_result = subprocess.run(dump_command, env=app_env,
                                                    capture_output=True, text=True, check=False, timeout=180)
                                            except subprocess.TimeoutExpired as expired:
                                                timed_out = True
                                                class _TimedOutDump:
                                                    returncode = 124
                                                    stdout = ""
                                                    stderr = "dump timed out after 180 seconds"
                                                dump_result = _TimedOutDump()
                                                if isinstance(expired.stdout, str) and expired.stdout:
                                                    dump_result.stdout = expired.stdout
                                            dump_entry = {
                                                "step": 7, "operation": "read_only_ax_dump",
                                                "command_shape": ["<compiled privacy-driver>", "dump", pid,
                                                    "docs/development/evidence/save-smoke/20261113b-panel-probe/ax-dump-panel.txt"],
                                                "exit_code": dump_result.returncode,
                                                "timed_out": timed_out,
                                                "stdout": sanitize_full(dump_result.stdout, [work, home, ROOT]),
                                                "stderr": sanitize_full(dump_result.stderr, [work, home, ROOT]),
                                            }
                                            doc["driver_steps"].append(dump_entry)
                                            if dump_result.returncode == 0 and AX_DUMP_PATH.is_file():
                                                dump_text = AX_DUMP_PATH.read_text(encoding="utf-8", errors="replace")
                                                node_match = re.search(r"\bnodes=(\d+)\b", dump_result.stdout)
                                                doc["ax_dump"] = {
                                                    "captured_before_press": True,
                                                    "full_text": dump_text,
                                                    "element_count": int(node_match.group(1)) if node_match else None,
                                                    "output_path": "docs/development/evidence/save-smoke/20261113b-panel-probe/ax-dump-panel.txt",
                                                    "sha256": sha256_file(AX_DUMP_PATH),
                                                }
                                            else:
                                                doc["ax_dump"] = {
                                                    "captured_before_press": False,
                                                    "timed_out": timed_out,
                                                    "output_path": "docs/development/evidence/save-smoke/20261113b-panel-probe/ax-dump-panel.txt",
                                                    "note": "dump did not produce usable output; the single press continues anyway",
                                                }
                                            press = invoke_driver(smoke, driver, pid, "confirm_save_panel",
                                                ["panel-press", pid, "Save"], work, home)
                                            press["step"] = 8
                                            press["exactly_one_attempt"] = True
                                            doc["driver_steps"].append(press)
                                            doc["panel_press"] = {"attempt_count": 1, "record": press}
                                            # This is the first journal sample after the sole press; do not wait or retry.
                                            doc["journal_samples"]["immediately_after_press_pre_teardown"] = sample_journal(smoke, journal, work)
                                            if press["exit_code"] != 0:
                                                doc["launch"]["stop_reason"] = "panel_press_failed_no_retry"
                                            else:
                                                doc["launch"]["stop_reason"] = None
                            except Exception as error:
                                doc["errors"].append(f"{type(error).__name__}: {error}")
                                if doc["launch"]["stop_reason"] is None:
                                    doc["launch"]["stop_reason"] = "probe_runtime_error"
                            finally:
                                # The panel action is never repeated; terminate only owned processes by SIGTERM.
                                doc["teardown"]["app"] = terminate_and_poll(app_proc, "candidate")
                                doc["teardown"]["mock"] = terminate_and_poll(mock_proc, "mock")
                                try:
                                    stack.close()
                                except Exception as error:
                                    doc["errors"].append(f"owned_process_cleanup: {type(error).__name__}: {error}")
                                if journal is not None:
                                    doc["journal_samples"]["after_process_teardown"] = sample_journal(smoke, journal, work)
                                    doc["journal_samples"]["final_mock_route_summary"] = smoke.route_summary(journal)
                                try:
                                    after_pids = smoke.app_pids(gui)
                                    doc["teardown"]["app_pids_after"] = {"pids": after_pids, "empty": not after_pids}
                                except Exception as error:
                                    doc["teardown"]["app_pids_after"] = {"error": f"{type(error).__name__}: {error}"}
                                doc["teardown"]["crash_inventory_after"] = smoke.crash_inventory()
                                old_crashes = doc["teardown"]["crash_inventory_before"] or {}
                                new_crashes = doc["teardown"]["crash_inventory_after"] or {}
                                doc["teardown"]["new_crash_reports"] = sorted(
                                    key for key, value in new_crashes.items() if old_crashes.get(key) != value)
                                if doc["journal_samples"]["immediately_after_press_pre_teardown"] is not None:
                                    pre = doc["journal_samples"]["immediately_after_press_pre_teardown"]["route_summary"]
                                    post = doc["journal_samples"]["after_process_teardown"]["route_summary"]
                                    doc["journal_samples"]["comparison"] = {
                                        "identical": pre == post,
                                        "pre_teardown_request_count": pre["request_count"],
                                        "post_teardown_request_count": post["request_count"],
                                    }
                                else:
                                    doc["journal_samples"]["comparison"] = {
                                        "status": "no_post_press_sample_because_step_8_was_not_attempted"}

            temp_state["work_removed"] = not Path(temporary).exists()
            temp_state["home_removed"] = not home.exists()
            temp_state["scratch_removed"] = not scratch.exists()
            doc["teardown"]["temporary_paths"] = temp_state
    except Exception as error:
        doc["errors"].append(f"{type(error).__name__}: {error}")
        if doc["launch"]["stop_reason"] is None:
            doc["launch"]["stop_reason"] = "probe_setup_error"
        if doc["outcome"] != "blocked":
            doc["outcome"] = "partial"
    finally:
        if lock_fd is not None:
            try:
                fcntl.flock(lock_fd, fcntl.LOCK_UN)
                os.close(lock_fd)
                doc["launch"]["flock"]["released"] = True
            except OSError as error:
                doc["launch"]["flock"]["release_error"] = f"{type(error).__name__}: {error}"

    post = protected_manifest(smoke)
    delta = snapshot_delta(baseline, post)
    doc["read_only_checks"].update({"protected_set_after": post, "delta": delta,
                                     "unchanged": not any(delta.values())})
    doc["finished_utc"] = smoke.utc_now()
    if doc["launch"]["candidate_launches"] == 1 and len(doc["driver_steps"]) == 8:
        doc["outcome"] = "completed"
    elif doc["launch"]["stop_reason"] in {"candidate_pin_mismatch", "console_or_existing_app_gate",
            "probe_py_compile_failed", "driver_preflight_failed", "temporary_support_path_unverified",
            "flock_not_acquired", "app_already_running_under_lock", "app_already_running_before_launch",
            "candidate_pin_changed_before_launch"}:
        doc["outcome"] = "blocked"
    else:
        doc["outcome"] = "partial"

    written = []
    if Path(__file__).is_file():
        written.append({"path": "docs/development/evidence/save-smoke/20261113b-panel-probe/probe-panel.py",
                        "sha256": sha256_file(__file__)})
    if AX_DUMP_PATH.is_file():
        written.append({"path": "docs/development/evidence/save-smoke/20261113b-panel-probe/ax-dump-panel.txt",
                        "sha256": sha256_file(AX_DUMP_PATH)})
    written.append({"path": "docs/development/evidence/save-smoke/20261113b-panel-probe/probe-panel.json",
                    "sha256": None,
                    "note": "Self-digest is recorded in the separate handoff; embedding it here would change this file's digest."})
    doc["files_written"] = written
    smoke.write_receipt(RECEIPT_PATH, doc)
    print(json.dumps({"outcome": doc["outcome"], "launches": doc["launch"]["candidate_launches"],
                      "steps": len(doc["driver_steps"]), "stop_reason": doc["launch"]["stop_reason"],
                      "receipt_sha256": sha256_file(RECEIPT_PATH)}, sort_keys=True))
    return 0 if doc["outcome"] == "completed" else 2


if __name__ == "__main__":
    SMOKE = load_save_smoke()
    raise SystemExit(main())
