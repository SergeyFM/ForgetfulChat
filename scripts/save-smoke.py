#!/usr/bin/env python3
"""Run isolated save-flow scenarios against the pinned macOS release candidate."""
from collections import Counter
from contextlib import ExitStack
from datetime import datetime, timezone
import errno
import fcntl
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import plistlib
import platform
import shutil
import socket
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
CANDIDATE_BUNDLE = ROOT / "release/0.1.0-dev.20261112/ForgetfulChat.app"
CANDIDATE_BINARY = CANDIDATE_BUNDLE / "Contents/MacOS/ForgetfulChatApp"
DRIVER_SOURCE = ROOT / "scripts/privacy-driver.swift"
MOCK_SOURCE = ROOT / "scripts/privacy-mock-server.py"
FIXTURE_SOURCE = ROOT / "scripts/fixtures/gui-smoke-settings.json"
RECEIPTS = ROOT / "docs/development/evidence/save-smoke/20261113-save-variants"
EXPECTED_CANDIDATE_SHA256 = "7ca2c510db5986f2950d81fc60f24584fec52359f1f04d582ea4152b0a6924df"
EXPECTED_DRIVER_SHA256 = "765a0211256f729c2660ce768c2f5d3d1a63a4981c8b292ac4c3ed8c07134d60"
PRIOR_RECEIPTS = (
    ROOT / "docs/development/evidence/save-smoke/20261112-150322-795526/evidence.json",
    ROOT / "docs/development/evidence/save-smoke/20261112-150456-177480/evidence.json",
)
TRACE_NOTE = (
    "Continuous fs_usage trace not obtained: the prior root-required probe exited 1; "
    "no privilege escalation was attempted. Before/after snapshots are not a continuous trace."
)
ASSISTANT_CANARY = "PRIVACY_CANARY_ASSISTANT_003"
FILE_ASSET_ROUTE = "/assets/file-NEXT.txt"
WRITE_ERROR_TEXT = "The file could not be saved. The previous file was kept."
SCENARIOS = (
    {"id": "save-01-cancel", "kind": "cancel", "filename": "cancel.txt"},
    {"id": "save-01-overwrite", "kind": "overwrite", "filename": "overwrite.txt"},
    {"id": "save-02-permission", "kind": "permission", "filename": "permission.txt"},
    {"id": "save-02-out-of-space", "kind": "out-of-space", "filename": "out-of-space.txt"},
    {"id": "save-02-cancel-during", "kind": "cancel-during", "filename": "cancel-during.txt"},
    {"id": "save-03-url-save", "kind": "url-save", "filename": "file-NEXT.txt"},
    {"id": "save-03-url-open", "kind": "url-open", "filename": "file-NEXT.txt"},
)


class ScenarioError(RuntimeError):
    """Represent a bounded, sanitized scenario operation failure."""


def load_script(path, module_name):
    """Load an existing project helper without modifying its source or import path."""
    spec = importlib.util.spec_from_file_location(module_name, path)
    if spec is None or spec.loader is None:
        raise ScenarioError(f"Unable to load helper {path.name}.")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def sha256_file(path):
    """Return the SHA-256 digest of one existing file."""
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def utc_now():
    """Return the current UTC timestamp in an unambiguous ISO-8601 form."""
    return datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")


def prior_receipt_refs():
    """Measure the two already-passed saves and never launch them again."""
    refs = []
    for path in PRIOR_RECEIPTS:
        if not path.is_file():
            raise ScenarioError(f"Required prior save receipt is missing: {path.name}")
        document = json.loads(path.read_text(encoding="utf-8"))
        if document.get("status") != "passed":
            raise ScenarioError(f"Prior save receipt is not marked passed: {path.name}")
        refs.append({
            "path": path.relative_to(ROOT).as_posix(),
            "status": "passed",
            "sha256": sha256_file(path),
            "rerun": False,
        })
    return refs


def load_helpers():
    """Load the established GUI and mock helpers as read-only dependencies."""
    return load_script(ROOT / "scripts/gui-smoke.py", "save_smoke_gui"), load_script(
        MOCK_SOURCE, "save_smoke_mock"
    )


def build_driver(scratch):
    """Compile the unchanged privacy driver into an isolated temporary directory."""
    driver = scratch / "privacy-driver"
    module_cache = scratch / "swift-module-cache"
    module_cache.mkdir(mode=0o700)
    sdk = subprocess.run(
        ["xcrun", "--show-sdk-path"], capture_output=True, text=True, check=False, timeout=20
    )
    if sdk.returncode != 0 or not sdk.stdout.strip():
        raise ScenarioError("Unable to resolve the installed macOS SDK for the existing driver.")
    result = subprocess.run(
        ["swiftc", "-sdk", sdk.stdout.strip(), "-module-cache-path", str(module_cache),
         str(DRIVER_SOURCE), "-o", str(driver)],
        capture_output=True, text=True, check=False, timeout=120,
    )
    if result.returncode != 0:
        raise ScenarioError(f"Existing driver compile exited {result.returncode}.")
    return driver


def driver_preflight(driver):
    """Run the driver's non-app GUI permission check once before scenario launches."""
    result = subprocess.run([str(driver), "preflight"], capture_output=True, text=True,
                            check=False, timeout=20)
    if result.returncode != 0:
        raise ScenarioError(f"Existing GUI driver preflight exited {result.returncode}.")
    return {"exit": result.returncode, "result": "passed"}


def crash_inventory():
    """Count matching app crash reports using filenames and stat metadata only."""
    root = Path.home() / "Library/Logs/DiagnosticReports"
    reports = {}
    if root.is_dir():
        for item in root.iterdir():
            if item.is_file() and item.name.startswith(("ForgetfulChatApp", "ForgetfulChat")):
                try:
                    info = item.stat()
                except OSError:
                    continue
                reports[item.name] = {"mtime_ns": info.st_mtime_ns, "size_bytes": info.st_size}
    return reports


def app_pids(gui):
    """Return current same-user app PIDs without inspecting other processes."""
    result = subprocess.run(
        ["pgrep", "-x", "-u", str(os.getuid()), "ForgetfulChatApp"],
        capture_output=True, text=True, check=False, timeout=5,
    )
    if result.returncode not in (0, 1):
        raise ScenarioError("Unable to verify ForgetfulChatApp process teardown.")
    return [int(item) for item in result.stdout.split() if item.isdigit()]


def snapshot_tree(root):
    """Capture a metadata-and-hash filesystem snapshot without retaining file bytes."""
    entries = {}
    if not root.exists():
        return {"root_exists": False, "entry_count": 0, "entries": []}
    for current, dirnames, filenames in os.walk(root, topdown=True, followlinks=False):
        current_path = Path(current)
        for name in sorted(dirnames):
            item = current_path / name
            rel = item.relative_to(root).as_posix()
            try:
                info = item.lstat()
            except OSError:
                continue
            if item.is_symlink():
                entries[rel] = {"kind": "symlink", "mode": oct(info.st_mode & 0o777),
                                "target_sha256": hashlib.sha256(os.readlink(item).encode()).hexdigest()}
                dirnames.remove(name)
            else:
                entries[rel] = {"kind": "directory", "mode": oct(info.st_mode & 0o777)}
        for name in sorted(filenames):
            item = current_path / name
            rel = item.relative_to(root).as_posix()
            try:
                info = item.lstat()
                if item.is_symlink():
                    entry = {"kind": "symlink", "mode": oct(info.st_mode & 0o777),
                             "target_sha256": hashlib.sha256(os.readlink(item).encode()).hexdigest()}
                elif item.is_file():
                    entry = {"kind": "file", "mode": oct(info.st_mode & 0o777),
                             "size_bytes": info.st_size, "sha256": sha256_file(item)}
                else:
                    entry = {"kind": "other", "mode": oct(info.st_mode & 0o777),
                             "size_bytes": info.st_size}
                entries[rel] = entry
            except OSError as exc:
                entries[rel] = {"kind": "unreadable", "error": type(exc).__name__}
    return {"root_exists": True, "entry_count": len(entries),
            "entries": [{"path": key, **entries[key]} for key in sorted(entries)]}


def snapshot_delta(before, after):
    """Summarize changes between two hashed temporary-home snapshots."""
    old = {entry["path"]: entry for entry in before.get("entries", [])}
    new = {entry["path"]: entry for entry in after.get("entries", [])}
    added = sorted(new.keys() - old.keys())
    removed = sorted(old.keys() - new.keys())
    changed = sorted(path for path in old.keys() & new.keys() if old[path] != new[path])
    return {"added_paths": added, "removed_paths": removed, "changed_paths": changed}


def sanitize_text(text, roots, substitutions):
    """Remove home/work paths and synthetic prompt text from command diagnostics."""
    value = text or ""
    for root in sorted((str(p) for p in roots if p), key=len, reverse=True):
        value = value.replace(root, "[TEMP]")
    for secretish in substitutions:
        if secretish:
            value = value.replace(secretish, "[REDACTED-SYNTHETIC]")
    return value.strip()[:500]


def call_driver(driver, pid, operation, command, *, work, home, synthetic=()):
    """Invoke one existing Accessibility command and retain only sanitized output."""
    result = subprocess.run([str(driver), *command], capture_output=True, text=True,
                            check=False, timeout=30)
    output = sanitize_text(result.stdout + result.stderr,
                           [work, home, Path.home(), ROOT], synthetic)
    action = {"operation": operation, "exit": result.returncode, "output": output}
    if result.returncode != 0:
        raise ScenarioError(f"Driver operation {operation} exited {result.returncode}.")
    return action


def route_summary(journal):
    """Aggregate metadata-only mock request lines and SSE completion counts."""
    counts = Counter()
    events = Counter()
    if journal.is_file():
        for line in journal.read_text(encoding="utf-8", errors="replace").splitlines():
            fields = line.split("\t")
            if len(fields) >= 3 and fields[0] in {"GET", "POST", "PUT", "DELETE", "PATCH"}:
                counts[(fields[0], fields[1], fields[2])] += 1
            elif fields and fields[0] == "SSE_BODY_SENT":
                events[fields[0]] += 1
    routes = [{"method": method, "path": path, "status": status, "count": count}
              for (method, path, status), count in sorted(counts.items())]
    return {"metadata_only": True, "request_count": sum(counts.values()), "routes": routes,
            "events": dict(sorted(events.items())), "payloads_recorded": False}


def route_count(mock_summary, method, path, status="200"):
    """Return a route count from an already-parsed mock summary."""
    return sum(row["count"] for row in mock_summary["routes"]
               if (row["method"], row["path"], row["status"]) == (method, path, status))


def wait_for_route(journal, method, path, timeout=25):
    """Poll only the mock's sanitized route log for an expected request."""
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        summary = route_summary(journal)
        if route_count(summary, method, path) >= 1:
            return True
        time.sleep(0.1)
    return False


def prepare_capacity_mount(work, mountpoint):
    """Create a disposable user-owned disk image and fill it to verified ENOSPC."""
    image = work / "capacity-fixture.dmg"
    create = subprocess.run(
        ["hdiutil", "create", "-quiet", "-size", "64m", "-fs", "HFS+",
         "-volname", "SaveSmoke", "-format", "UDRW", str(image)],
        capture_output=True, text=True, check=False, timeout=40,
    )
    if create.returncode != 0:
        return {"available": False, "stage": "image-create", "exit": create.returncode}
    mountpoint.mkdir(mode=0o700, parents=True, exist_ok=True)
    attach = subprocess.run(
        ["hdiutil", "attach", "-quiet", "-nobrowse", "-mountpoint", str(mountpoint), str(image)],
        capture_output=True, text=True, check=False, timeout=40,
    )
    if attach.returncode != 0:
        return {"available": False, "stage": "image-attach", "exit": attach.returncode}
    fill_path = mountpoint / ".capacity-fixture.bin"
    block = bytes(1024 * 1024)
    wrote = 0
    exhausted = False
    try:
        with fill_path.open("wb", buffering=0) as stream:
            while wrote < 128 * 1024 * 1024:
                try:
                    count = stream.write(block)
                except OSError as exc:
                    if exc.errno in (errno.ENOSPC, errno.EDQUOT):
                        exhausted = True
                        break
                    raise
                if count is None or count <= 0:
                    break
                wrote += count
                if count < len(block):
                    exhausted = True
                    break
    except OSError as exc:
        if exc.errno in (errno.ENOSPC, errno.EDQUOT):
            exhausted = True
        else:
            return {"available": False, "stage": "fill", "exit": None}
    stats = os.statvfs(mountpoint)
    available = stats.f_bavail * stats.f_frsize
    return {"available": exhausted and available < stats.f_frsize,
            "stage": "ready" if exhausted and available < stats.f_frsize else "not-full",
            "mountpoint_relative": "Saves", "fixture_bytes": wrote,
            "available_bytes_before_save": available,
            "filesystem_block_bytes": stats.f_frsize,
            "attach_exit": attach.returncode, "create_exit": create.returncode,
            "image_path_private": True}


def detach_capacity_mount(mountpoint, attached):
    """Detach only the disk image this scenario mounted, with one safe force retry."""
    if not attached:
        return {"attempted": False, "detached": True}
    result = subprocess.run(["hdiutil", "detach", str(mountpoint)], capture_output=True,
                           text=True, check=False, timeout=30)
    if result.returncode == 0:
        return {"attempted": True, "detached": True, "exit": 0}
    forced = subprocess.run(["hdiutil", "detach", "-force", str(mountpoint)],
                            capture_output=True, text=True, check=False, timeout=30)
    return {"attempted": True, "detached": forced.returncode == 0,
            "exit": result.returncode, "force_exit": forced.returncode}


def write_receipt(path, document):
    """Create one final JSON receipt without replacing an existing scenario result."""
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with path.open("x", encoding="utf-8") as stream:
        json.dump(document, stream, indent=2, sort_keys=True)
        stream.write("\n")
        stream.flush()
        os.fsync(stream.fileno())


def run_scenario(scenario, driver, gui, mock, prior_refs, os_info, baseline_crashes):
    """Execute one missing scenario once, then persist its metadata-only evidence."""
    scenario_id = scenario["id"]
    receipt_path = RECEIPTS / f"{scenario_id}.json"
    if receipt_path.exists():
        return {"scenario": scenario_id, "skipped": True, "reason": "receipt already exists"}

    started = utc_now()
    result = {
        "schema": "forgetfulchat-save-smoke-receipt-v1",
        "scenario_id": scenario_id,
        "started_utc": started,
        "candidate": {"bundle_relative_path": CANDIDATE_BUNDLE.relative_to(ROOT).as_posix(),
                      "binary_sha256_expected": EXPECTED_CANDIDATE_SHA256},
        "driver": {"source_relative_path": DRIVER_SOURCE.relative_to(ROOT).as_posix(),
                   "source_sha256_expected": EXPECTED_DRIVER_SHA256},
        "environment": os_info,
        "prior_passed_saves": prior_refs,
        "trace": {"status": "not_obtained", "probe_exit": 1, "note": TRACE_NOTE},
        "mock": {"metadata_only": True, "request_count": 0, "routes": [],
                 "events": {}, "payloads_recorded": False},
        "priv03_filesystem": {"method": "before/after metadata and SHA-256 snapshots only",
                               "continuous_trace": "not obtained", "before": None,
                               "after": None, "delta": None},
        "execution": {"mock_server_launches": 0, "app_launches": 0,
                      "temporary_app_homes": 1, "app_pid": None,
                      "app_processes_after_teardown": None,
                      "temporary_app_home_removed": False,
                      "crash_reports_before": len(baseline_crashes),
                      "crash_reports_after": None, "new_crash_reports": None},
        "driver_actions": [],
        "observations": {},
        "verdict": {"status": "partial", "reason": "Scenario did not complete."},
    }
    work_path = None
    home_path = None
    journal = None
    mock_proc = None
    app_proc = None
    app_started = False
    attached = False
    capacity = {"available": False, "stage": "not-attempted"}
    permission_dir = None
    cleanup_error = None
    success = False
    reason = ""

    try:
        with tempfile.TemporaryDirectory(prefix=f"save-{scenario_id}-") as temporary:
            work = Path(temporary)
            home = work / "home"
            home.mkdir(mode=0o700)
            (home / "tmp").mkdir(mode=0o700)
            (home / "Library" / "Application Support" / "ForgetfulChat").mkdir(
                mode=0o700, parents=True
            )
            (home / "Saves").mkdir(mode=0o700)
            work_path, home_path = work, home
            result["execution"]["temporary_home_kind"] = "isolated HOME and CFFIXED_USER_HOME"
            app_env = os.environ.copy()
            app_env.update({"HOME": str(home), "CFFIXED_USER_HOME": str(home),
                            "TMPDIR": str(home / "tmp")})
            gui.require_console()
            if app_pids(gui):
                raise ScenarioError("A same-user app process exists; scenario was not launched.")

            journal = work / "mock-metadata.log"
            mock_stdout = work / "mock.stdout"
            with ExitStack() as stack:
                mock_proc = stack.enter_context(gui.owned_process(
                    [sys.executable, str(MOCK_SOURCE), "--port", "0", "--log-file", str(journal)],
                    mock_stdout,
                ))
                result["execution"]["mock_server_launches"] = 1
                port = gui.mock_port(mock_proc, mock_stdout)
                result["execution"]["mock_bind_host"] = "127.0.0.1"
                result["execution"]["mock_port"] = port
                fixture_bytes = gui.fixture(port)
                config_path = home / "Library" / "Application Support" / "ForgetfulChat" / "config.json"
                config_path.write_bytes(fixture_bytes)
                config_path.chmod(0o600)

                support = subprocess.run([str(driver), "support-path"], env=app_env,
                                         capture_output=True, text=True, check=False, timeout=15)
                expected_support = str(home / "Library" / "Application Support")
                if support.returncode != 0 or support.stdout.strip() != expected_support:
                    raise ScenarioError("Temporary Application Support path did not verify.")
                result["execution"]["temporary_support_path_verified"] = True

                target_dir = home / "Saves"
                target = target_dir / scenario["filename"]
                if scenario["kind"] == "overwrite":
                    target.write_bytes(b"PRIVACY_PREEXISTING_SAVE_SENTINEL\n")
                    target.chmod(0o600)
                    result["observations"]["preexisting_target_sha256"] = sha256_file(target)
                elif scenario["kind"] == "permission":
                    permission_dir = target_dir / "Permission"
                    permission_dir.mkdir(mode=0o700)
                    target = permission_dir / scenario["filename"]
                    target.write_bytes(b"PRIVACY_PERMISSION_SENTINEL\n")
                    target.chmod(0o400)
                    permission_dir.chmod(0o500)
                    result["observations"]["preexisting_target_sha256"] = sha256_file(target)
                    target_dir = permission_dir
                elif scenario["kind"] == "out-of-space":
                    capacity = prepare_capacity_mount(work, target_dir)
                    attached = capacity.get("attach_exit") == 0 and capacity.get("stage") in ("ready", "not-full")
                    result["observations"]["capacity_fixture"] = capacity

                before_snapshot = snapshot_tree(home)
                result["priv03_filesystem"]["before"] = before_snapshot
                result["execution"]["home_snapshot_relative_scope"] = "isolated temporary app home only"

                def finalize_after_snapshot():
                    after_snapshot = snapshot_tree(home)
                    result["priv03_filesystem"]["after"] = after_snapshot
                    result["priv03_filesystem"]["delta"] = snapshot_delta(before_snapshot, after_snapshot)

                stack.callback(finalize_after_snapshot)

                candidate_hash = sha256_file(CANDIDATE_BINARY)
                driver_hash = sha256_file(DRIVER_SOURCE)
                result["candidate"]["binary_sha256_measured"] = candidate_hash
                result["driver"]["source_sha256_measured"] = driver_hash
                result["candidate"]["bundle_identifier"] = plistlib.loads(
                    (CANDIDATE_BUNDLE / "Contents/Info.plist").read_bytes()
                ).get("CFBundleIdentifier")
                result["candidate"]["version"] = plistlib.loads(
                    (CANDIDATE_BUNDLE / "Contents/Info.plist").read_bytes()
                ).get("CFBundleShortVersionString")
                if candidate_hash != EXPECTED_CANDIDATE_SHA256:
                    raise ScenarioError("Pinned candidate SHA-256 mismatch; app launch refused.")
                if driver_hash != EXPECTED_DRIVER_SHA256:
                    raise ScenarioError("Pinned privacy-driver SHA-256 mismatch; app launch refused.")

                lock_path = Path(tempfile.gettempdir()) / "forgetfulchat-gui-smoke.lock"
                with lock_path.open("a+") as lock:
                    try:
                        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    except BlockingIOError as exc:
                        raise ScenarioError("Another GUI smoke test holds the exclusive lock.") from exc
                    gui.require_console()
                    if app_pids(gui):
                        raise ScenarioError("A same-user app process appeared before launch.")
                    with stack:
                        app_proc = stack.enter_context(gui.owned_process(
                            [str(CANDIDATE_BINARY)], work / "app.stdout", env=app_env
                        ))
                        app_started = True
                        result["execution"]["app_launches"] = 1
                        result["execution"]["app_pid"] = app_proc.pid
                        pid = str(app_proc.pid)
                        app_actions = result["driver_actions"]
                        synthetic_prompt = "PRIVSCN-SLOW PRIVACY_SAVE_PROBE" if scenario["kind"] == "cancel-during" else "PRIVACY_SAVE_PROBE"
                        action = call_driver(driver, pid, "submit_synthetic_chat", [
                            "fill", pid, synthetic_prompt
                        ], work=work, home=home, synthetic=(synthetic_prompt,))
                        app_actions.append(action)
                        action = call_driver(driver, pid, "send_synthetic_chat", [
                            "press", pid, "Send"
                        ], work=work, home=home)
                        app_actions.append(action)
                        action = call_driver(driver, pid, "wait_for_synthetic_assistant", [
                            "wait-text", pid, ASSISTANT_CANARY, "20"
                        ], work=work, home=home, synthetic=(ASSISTANT_CANARY,))
                        app_actions.append(action)
                        result["observations"]["file_route_before_explicit_action"] = route_count(
                            route_summary(journal), "GET", FILE_ASSET_ROUTE
                        )

                        if scenario["kind"] == "url-open":
                            action = call_driver(driver, pid, "open_file_url_in_browser", [
                                "press", pid, "Open file-NEXT.txt in browser"
                            ], work=work, home=home)
                            app_actions.append(action)
                            browser_get = wait_for_route(journal, "GET", FILE_ASSET_ROUTE, timeout=30)
                            result["observations"]["browser_asset_request_observed"] = browser_get
                            result["observations"]["external_browser_may_retain_download"] = True
                            success = browser_get
                            reason = ("The explicit Open action caused one loopback asset GET; "
                                      "the app did not save a copy into its temporary home.") if success else "The browser asset GET was not observed after the explicit Open action."
                        else:
                            action = call_driver(driver, pid, "open_file_save_panel", [
                                "press", pid, "Save file-NEXT.txt"
                            ], work=work, home=home)
                            app_actions.append(action)
                            if scenario["kind"] == "out-of-space" and not capacity.get("available"):
                                action = call_driver(driver, pid, "navigate_save_panel_to_fixture", [
                                    "panel-goto", pid, str(target_dir)
                                ], work=work, home=home)
                                app_actions.append(action)
                                action = call_driver(driver, pid, "set_save_panel_filename", [
                                    "panel-name", pid, scenario["filename"]
                                ], work=work, home=home)
                                app_actions.append(action)
                                action = call_driver(driver, pid, "cancel_unavailable_capacity_panel", [
                                    "panel-cancel", pid
                                ], work=work, home=home)
                                app_actions.append(action)
                                success = False
                                reason = "No user-owned full volume was available; the save was canceled without claiming an out-of-space result."
                            else:
                                action = call_driver(driver, pid, "navigate_save_panel_to_fixture", [
                                    "panel-goto", pid, str(target_dir)
                                ], work=work, home=home)
                                app_actions.append(action)
                                action = call_driver(driver, pid, "set_save_panel_filename", [
                                    "panel-name", pid, scenario["filename"]
                                ], work=work, home=home)
                                app_actions.append(action)
                                if scenario["kind"] in ("cancel", "cancel-during"):
                                    action = call_driver(driver, pid, "cancel_save_panel", [
                                        "panel-cancel", pid
                                    ], work=work, home=home)
                                    app_actions.append(action)
                                    result["observations"]["save_panel_canceled"] = True
                                    result["observations"]["file_transfer_completed_before_panel"] = True
                                    if scenario["kind"] == "cancel-during":
                                        success = False
                                        reason = ("Panel cancellation and no-write behavior were exercised, but the existing driver "
                                                  "has no control to cancel an in-flight asset transfer; the asset is fetched "
                                                  "before the native Save panel appears.")
                                    else:
                                        success = not target.exists()
                                        reason = "The native Save panel was canceled and no destination file was created." if success else "A file remained after canceling the Save panel."
                                else:
                                    action = call_driver(driver, pid, "confirm_save_panel", [
                                        "panel-press", pid, "Save"
                                    ], work=work, home=home)
                                    app_actions.append(action)
                                    if scenario["kind"] in ("overwrite", "permission"):
                                        try:
                                            action = call_driver(driver, pid, "confirm_native_overwrite", [
                                                "press", pid, "Replace"
                                            ], work=work, home=home)
                                            app_actions.append(action)
                                        except (ScenarioError, subprocess.TimeoutExpired):
                                            result["observations"]["replace_confirmation_observed"] = False
                                            if scenario["kind"] == "permission":
                                                success = (target.is_file() and
                                                           sha256_file(target) == result["observations"].get("preexisting_target_sha256"))
                                                reason = ("The protected destination remained unchanged, but the native Replace/write "
                                                          "path could not be confirmed by the available driver.")
                                            else:
                                                raise
                                        else:
                                            result["observations"]["replace_confirmation_observed"] = True
                                    if scenario["kind"] == "overwrite":
                                        action = call_driver(driver, pid, "wait_for_save_success", [
                                            "wait-text", pid, "Saved.", "20"
                                        ], work=work, home=home)
                                        app_actions.append(action)
                                        expected = mock.deterministic_file("default")
                                        success = (target.is_file() and target.read_bytes() == expected and
                                                   (target.stat().st_mode & 0o777) == 0o600)
                                        reason = "The approved existing target was atomically replaced with the fixture bytes." if success else "The overwritten target did not match the expected fixture bytes and mode."
                                    elif scenario["kind"] == "permission":
                                        action = call_driver(driver, pid, "wait_for_write_failure", [
                                            "wait-text", pid, WRITE_ERROR_TEXT, "20"
                                        ], work=work, home=home)
                                        app_actions.append(action)
                                        success = (target.is_file() and
                                                   sha256_file(target) == result["observations"].get("preexisting_target_sha256") and
                                                   (target.stat().st_mode & 0o777) == 0o400)
                                        reason = "The permission-denied save displayed the sanitized write error and preserved the existing file." if success else "The protected file was not preserved as expected."
                                    elif scenario["kind"] == "out-of-space":
                                        action = call_driver(driver, pid, "wait_for_write_failure", [
                                            "wait-text", pid, WRITE_ERROR_TEXT, "20"
                                        ], work=work, home=home)
                                        app_actions.append(action)
                                        success = (target_dir.is_mount() and not target.exists() and
                                                   capacity.get("available") and
                                                   not list(target_dir.glob(".forgetfulchat-save-*.tmp")))
                                        reason = "The full user-owned volume rejected the save; no destination or atomic temporary file remained." if success else "Out-of-space was not proven by the destination and filesystem checks."
                                    else:
                                        action = call_driver(driver, pid, "wait_for_save_success", [
                                            "wait-text", pid, "Saved.", "20"
                                        ], work=work, home=home)
                                        app_actions.append(action)
                                        expected = mock.deterministic_file("default")
                                        success = (target.is_file() and target.read_bytes() == expected and
                                                   (target.stat().st_mode & 0o777) == 0o600)
                                        reason = "The explicit URL save wrote the fetched fixture bytes to the selected temporary destination." if success else "The URL-save target did not match the expected fixture bytes and mode."

                        result["observations"]["file_route_after_explicit_action"] = route_count(
                            route_summary(journal), "GET", FILE_ASSET_ROUTE
                        )
                        result["observations"]["chat_post_count"] = route_count(
                            route_summary(journal), "POST", "/v1/chat/completions"
                        )
                        if scenario["kind"] != "url-open":
                            result["observations"]["asset_get_count"] = route_count(
                                route_summary(journal), "GET", FILE_ASSET_ROUTE
                            )
                        else:
                            result["observations"]["asset_get_count"] = route_count(
                                route_summary(journal), "GET", FILE_ASSET_ROUTE
                            )
                        result["observations"]["preaction_download_absent"] = (
                            result["observations"]["file_route_before_explicit_action"] == 0
                        )
                        if result["observations"]["chat_post_count"] != 1:
                            success = False
                            reason = "Expected exactly one synthetic chat request; observed a different count."
                        if not result["observations"]["preaction_download_absent"]:
                            success = False
                            reason = "The asset route was requested before an explicit Save/Open action."
                        if scenario["kind"] in ("cancel", "cancel-during") and result["observations"]["asset_get_count"] != 1:
                            success = False
                            reason = "Expected exactly one asset fetch after Save; observed a different count."
                        if scenario["kind"] in ("overwrite", "permission", "out-of-space", "url-save") and result["observations"]["asset_get_count"] != 1:
                            success = False
                            reason = "Expected exactly one asset fetch after Save; observed a different count."
                        if scenario["kind"] == "url-open" and result["observations"]["asset_get_count"] != 1:
                            success = False
                            reason = "Expected exactly one asset fetch after Open; observed a different count."

                        # The existing driver cannot cancel the remote GET; don't claim in-flight cancellation.
                        if scenario["kind"] == "cancel-during":
                            success = False
                    result["execution"]["app_exit_after_teardown"] = app_proc.poll()
                result["execution"]["mock_exit_after_teardown"] = mock_proc.poll()
                result["mock"] = route_summary(journal)

            if permission_dir is not None:
                permission_dir.chmod(0o700)
            if attached:
                detach = detach_capacity_mount(target_dir, attached)
                result["observations"]["capacity_mount_teardown"] = detach
                if not detach.get("detached"):
                    cleanup_error = "The capacity disk image could not be detached safely."
                    reason = cleanup_error
                    success = False
                    raise ScenarioError(cleanup_error)
                attached = False

            pids_after = app_pids(gui)
            result["execution"]["app_processes_after_teardown"] = pids_after
            if pids_after:
                success = False
                reason = "A ForgetfulChatApp process remained after scenario teardown."
            result["execution"]["crash_reports_after"] = len(crash_inventory())
            current_crashes = crash_inventory()
            new_crashes = sorted(set(current_crashes) - set(baseline_crashes))
            result["execution"]["new_crash_reports"] = new_crashes
            if new_crashes:
                success = False
                reason = "A new ForgetfulChat crash report appeared during the scenario."
            result["execution"]["temporary_app_home_removed"] = not home.exists()

    except (ScenarioError, OSError, subprocess.SubprocessError, ValueError, json.JSONDecodeError) as exc:
        reason = str(exc) or type(exc).__name__
        result["observations"]["execution_error"] = type(exc).__name__
    except Exception as exc:
        reason = f"Unexpected {type(exc).__name__} during the bounded scenario."
        result["observations"]["execution_error"] = type(exc).__name__
    finally:
        if permission_dir is not None and permission_dir.exists():
            try:
                permission_dir.chmod(0o700)
            except OSError:
                pass
        if attached and home_path is not None:
            mountpoint = home_path / "Saves"
            detach = detach_capacity_mount(mountpoint, True)
            result["observations"]["capacity_mount_teardown"] = detach
            if not detach.get("detached"):
                cleanup_error = "Capacity volume remained mounted; temporary home retained for safety."
                result["execution"]["temporary_app_home_removed"] = False
                success = False
                reason = cleanup_error

    if home_path is not None:
        result["execution"]["temporary_app_home_removed"] = not home_path.exists()
    result["mock"] = route_summary(journal) if journal is not None else result["mock"]
    result["execution"]["crash_reports_after"] = len(crash_inventory())
    current_crashes = crash_inventory()
    result["execution"]["new_crash_reports"] = sorted(set(current_crashes) - set(baseline_crashes))
    try:
        remaining = app_pids(gui)
    except Exception:
        remaining = ["unverified"]
    result["execution"]["app_processes_after_teardown"] = remaining
    if not result["execution"]["temporary_app_home_removed"]:
        success = False
        reason = reason or "Temporary app home was not removed."
    if remaining:
        success = False
        reason = reason or "App process teardown could not be verified cleanly."
    if result["execution"]["new_crash_reports"]:
        success = False
        reason = reason or "A new crash report appeared during the scenario."
    result["finished_utc"] = utc_now()
    result["verdict"] = {"status": "passed" if success else "partial",
                          "reason": reason or ("Scenario checks passed." if success else "Scenario did not complete.")}
    write_receipt(receipt_path, result)
    return {"scenario": scenario_id, "skipped": False,
            "status": result["verdict"]["status"], "receipt": receipt_path.name}


def main():
    """Run each missing save scenario once in priority order and verify receipts."""
    gui, mock = load_helpers()
    RECEIPTS.mkdir(mode=0o700, parents=True, exist_ok=True)
    existing = sorted(path.name for path in RECEIPTS.glob("*.json"))
    expected_names = {f"{item['id']}.json" for item in SCENARIOS}
    unexpected = sorted(set(existing) - expected_names)
    if unexpected:
        raise ScenarioError("Unexpected JSON receipt exists in target directory; no scenario was rerun.")

    prior_refs = prior_receipt_refs()
    info = plistlib.loads((CANDIDATE_BUNDLE / "Contents/Info.plist").read_bytes())
    os_info = {"os_name": platform.system(), "os_version": platform.mac_ver()[0],
               "app_version": info.get("CFBundleShortVersionString"),
               "host_timezone": datetime.now().astimezone().tzname(),
               "test_scope": "synthetic loopback fixtures and isolated temporary homes"}
    baseline_crashes = crash_inventory()
    results = []

    with tempfile.TemporaryDirectory(prefix="save-smoke-driver-") as driver_tmp:
        driver = build_driver(Path(driver_tmp))
        preflight = driver_preflight(driver)
        print(json.dumps({"driver_preflight": preflight}, sort_keys=True))
        for scenario in SCENARIOS:
            path = RECEIPTS / f"{scenario['id']}.json"
            if path.exists():
                # Never inspect or rerun an existing scenario receipt beyond validating JSON syntax.
                json.loads(path.read_text(encoding="utf-8"))
                results.append({"scenario": scenario["id"], "skipped": True,
                                "reason": "receipt already exists"})
                continue
            outcome = run_scenario(scenario, driver, gui, mock, prior_refs, os_info, baseline_crashes)
            results.append(outcome)
            print(json.dumps(outcome, sort_keys=True))
            if not outcome.get("skipped"):
                # A receipt is the safe boundary; retain it before moving to the next case.
                if not (RECEIPTS / f"{scenario['id']}.json").is_file():
                    raise ScenarioError(f"Scenario receipt was not written: {scenario['id']}")

    final_json = []
    for scenario in SCENARIOS:
        path = RECEIPTS / f"{scenario['id']}.json"
        if not path.is_file():
            continue
        document = json.loads(path.read_text(encoding="utf-8"))
        final_json.append({"scenario": scenario["id"], "status": document["verdict"]["status"],
                           "sha256": sha256_file(path)})
    print(json.dumps({"receipt_count": len(final_json), "receipts": final_json,
                      "unexpected_json_receipts": sorted(
                          path.name for path in RECEIPTS.glob("*.json")
                          if path.name not in expected_names),
                      "app_processes_after_all": app_pids(gui),
                      "new_crash_reports_after_all": sorted(
                          set(crash_inventory()) - set(baseline_crashes)),
                      "all_temporary_homes_removed": all(
                          json.loads((RECEIPTS / f"{scenario['id']}.json").read_text(encoding="utf-8"))
                          .get("execution", {}).get("temporary_app_home_removed") is True
                          for scenario in SCENARIOS if (RECEIPTS / f"{scenario['id']}.json").is_file()
                      )}, sort_keys=True))
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except ScenarioError as exc:
        print(json.dumps({"fatal": str(exc)}, sort_keys=True), file=sys.stderr)
        raise SystemExit(2)
