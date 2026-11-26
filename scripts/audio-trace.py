#!/usr/bin/env python3
"""Run the synthetic audio GUI smoke under a private, process-filtered fs_usage trace."""
from __future__ import annotations

import argparse
from collections import Counter
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import plistlib
import platform
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from typing import Any


ROOT = Path(__file__).resolve().parent.parent
SMOKE_SCRIPT = ROOT / "scripts/audio-smoke.py"
SMOKE_EVIDENCE_ROOT = ROOT / "docs/development/evidence/followup-20261122/gui"
EVIDENCE_ROOT = ROOT / "docs/development/evidence/followup-20261122/privacy"
EXPECTED_BUNDLE_ID = "fm.sergey.ForgetfulChat"
PROCESS_NAME = "ForgetfulChatApp"
MAX_CHILD_SECONDS = 180
TRACE_STARTUP_SECONDS = 0.75
TRACE_STOP_SECONDS = 6
WRITE_LIKE_OPERATIONS = {
    "open", "openat", "write", "pwrite", "writev", "pwritev", "truncate", "ftruncate",
    "unlink", "unlinkat", "rename", "renameat", "mkdir", "mkdirat", "rmdir", "create",
    "link", "symlink", "copyfile", "clonefile", "exchangedata",
}
PATH_MARKERS = ("BUNDLE", "PROJECT", "HOSTHOME", "TMPDIR", "AUDIO_TEST_HOME", "AUDIO_DRIVER_TMP")


class TraceSetupError(Exception):
    """Carries a sanitized stage label for a wrapper setup failure."""

    def __init__(self, stage: str) -> None:
        """Creates one error without retaining command output or local path text."""
        super().__init__(stage)
        self.stage = stage


def sha256_file(path: Path) -> str:
    """Returns a file digest while reading in bounded chunks."""
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def hash_bundle(bundle: Path) -> str:
    """Hashes bundle entry names, kinds, modes, symlink targets and regular-file contents."""
    digest = hashlib.sha256()
    pending = [bundle]
    while pending:
        directory = pending.pop()
        try:
            entries = sorted(os.scandir(directory), key=lambda entry: entry.name)
        except OSError:
            raise TraceSetupError("bundle-read") from None
        for entry in entries:
            path = Path(entry.path)
            try:
                info = path.lstat()
            except OSError:
                raise TraceSetupError("bundle-read") from None
            relative = path.relative_to(bundle).as_posix().encode("utf-8", errors="surrogateescape")
            if path.is_symlink():
                kind = b"symlink"
                try:
                    payload = os.readlink(path).encode("utf-8", errors="surrogateescape")
                except OSError:
                    raise TraceSetupError("bundle-read") from None
            elif path.is_dir():
                kind = b"directory"
                payload = b""
                pending.append(path)
            elif path.is_file():
                kind = b"file"
                payload = b""
            else:
                kind = b"other"
                payload = b""
            digest.update(len(relative).to_bytes(8, "big"))
            digest.update(relative)
            digest.update(kind)
            digest.update((info.st_mode & 0o7777).to_bytes(4, "big"))
            digest.update(len(payload).to_bytes(8, "big"))
            digest.update(payload)
            if kind == b"file":
                try:
                    with path.open("rb") as stream:
                        for block in iter(lambda: stream.read(1024 * 1024), b""):
                            digest.update(block)
                except OSError:
                    raise TraceSetupError("bundle-read") from None
    return digest.hexdigest()


def inspect_bundle(raw_bundle: Path) -> tuple[Path, Path, dict[str, Any]]:
    """Validates the exact absolute app path and returns safe identity/hash metadata."""
    if not raw_bundle.is_absolute() or raw_bundle.is_symlink() or not raw_bundle.is_dir():
        raise TraceSetupError("bundle-path")
    bundle = raw_bundle.resolve(strict=True)
    info_path = bundle / "Contents/Info.plist"
    if info_path.is_symlink() or not info_path.is_file() or info_path.stat().st_size > 1024 * 1024:
        raise TraceSetupError("bundle-info")
    try:
        info = plistlib.loads(info_path.read_bytes())
    except (OSError, plistlib.InvalidFileException):
        raise TraceSetupError("bundle-info") from None
    executable_name = info.get("CFBundleExecutable")
    if not isinstance(executable_name, str) or not executable_name or "/" in executable_name:
        raise TraceSetupError("bundle-executable-name")
    executable = bundle / "Contents/MacOS" / executable_name
    if executable.is_symlink() or not executable.is_file() or not os.access(executable, os.X_OK):
        raise TraceSetupError("bundle-executable")
    bundle_id = info.get("CFBundleIdentifier")
    if bundle_id != EXPECTED_BUNDLE_ID:
        raise TraceSetupError("bundle-identifier")
    metadata = {
        "bundle_name": "ForgetfulChat.app",
        "bundle_id": EXPECTED_BUNDLE_ID,
        "bundle_version": str(info.get("CFBundleVersion", "unknown")),
        "short_version": str(info.get("CFBundleShortVersionString", "unknown")),
        "bundle_tree_sha256": hash_bundle(bundle),
        "executable_sha256": sha256_file(executable),
        "bundle_argument_was_absolute": True,
    }
    return bundle, executable, metadata


def create_evidence_directory() -> tuple[Path, str]:
    """Creates a unique private shared-evidence directory and returns its safe relative name."""
    if EVIDENCE_ROOT.is_symlink():
        raise TraceSetupError("evidence-root")
    EVIDENCE_ROOT.mkdir(mode=0o700, parents=True, exist_ok=True)
    if EVIDENCE_ROOT.is_symlink() or not EVIDENCE_ROOT.is_dir():
        raise TraceSetupError("evidence-root")
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    for suffix in range(1, 100):
        name = f"run-{stamp}-{os.getpid()}-{suffix:02d}"
        path = EVIDENCE_ROOT / name
        try:
            path.mkdir(mode=0o700)
            return path, path.relative_to(ROOT).as_posix()
        except FileExistsError:
            continue
    raise TraceSetupError("evidence-directory")


def process_children(root_pid: int) -> list[int]:
    """Returns the current descendant PIDs of one owned tracer process using a bounded ps read."""
    try:
        result = subprocess.run(
            ["/bin/ps", "-axo", "pid=,ppid="],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            check=False,
            timeout=3,
        )
    except (OSError, subprocess.SubprocessError):
        return []
    if result.returncode != 0:
        return []
    parents: dict[int, list[int]] = {}
    for line in result.stdout.splitlines():
        fields = line.split()
        if len(fields) != 2 or not all(field.isdecimal() for field in fields):
            continue
        child_pid, parent_pid = int(fields[0]), int(fields[1])
        parents.setdefault(parent_pid, []).append(child_pid)
    descendants: list[int] = []
    pending = [root_pid]
    while pending:
        parent_pid = pending.pop()
        for child_pid in parents.get(parent_pid, []):
            if child_pid not in descendants:
                descendants.append(child_pid)
                pending.append(child_pid)
    return descendants


def signal_owned_trace_processes(tracer: subprocess.Popen[bytes], sig: signal.Signals) -> None:
    """Signals only the captured tracer PID and its current descendants through noninteractive sudo."""
    targets = process_children(tracer.pid)
    targets.append(tracer.pid)
    for pid in reversed(targets):
        try:
            subprocess.run(
                ["/usr/bin/sudo", "-n", "/bin/kill", f"-{sig.name.removeprefix('SIG')}", str(pid)],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                check=False,
                timeout=3,
            )
        except (OSError, subprocess.SubprocessError):
            continue


def stop_trace(tracer: subprocess.Popen[bytes] | None) -> tuple[bool, int | None]:
    """Stops and reaps only this wrapper's tracer tree within fixed TERM/KILL deadlines."""
    if tracer is None:
        return True, None
    if tracer.poll() is None:
        signal_owned_trace_processes(tracer, signal.SIGTERM)
    try:
        return_code = tracer.wait(timeout=TRACE_STOP_SECONDS)
        return True, return_code
    except subprocess.TimeoutExpired:
        signal_owned_trace_processes(tracer, signal.SIGKILL)
    try:
        return_code = tracer.wait(timeout=2)
        return True, return_code
    except subprocess.TimeoutExpired:
        return False, None


def sanitize_trace_line(line: str, roots: list[tuple[str, str]]) -> str:
    """Replaces host/project/test roots and temporary directory names in one app-attributed trace row."""
    sanitized = line
    for old, label in sorted(roots, key=lambda pair: len(pair[0]), reverse=True):
        if old:
            volume_alias = "/System/Volumes/Data" + old
            sanitized = sanitized.replace(volume_alias, label)
            sanitized = sanitized.replace(old, label)
    sanitized = re.sub(r"forgetfulchat-audio-home-[A-Za-z0-9._-]+", "AUDIO_TEST_HOME", sanitized)
    sanitized = re.sub(r"forgetfulchat-audio-driver-[A-Za-z0-9._-]+", "AUDIO_DRIVER_TMP", sanitized)
    sanitized = re.sub(r"(?<![A-Za-z0-9_])(?:/private)?/var/folders/[^\s]+", "TMPDIR", sanitized)
    sanitized = re.sub(r"(?<![A-Za-z0-9_])(?:/System/Volumes/Data)?/Users/[^/\s]+", "HOSTHOME", sanitized)
    return sanitized.rstrip("\r\n")


def attributed_rows(raw_path: Path, bundle: Path, scratch: Path) -> list[str]:
    """Keeps only ForgetfulChatApp process rows and writes normalized private-path tokens."""
    process_pattern = re.compile(rf"^{re.escape(PROCESS_NAME)}(?:\.[0-9]+)?$")
    home = Path.home().resolve()
    tmp = Path(tempfile.gettempdir()).resolve()
    roots = [
        (str(bundle), "BUNDLE"),
        (str(ROOT.resolve()), "PROJECT"),
        (str(home), "HOSTHOME"),
        (str(scratch), "SCRATCH"),
        (str(tmp), "TMPDIR"),
    ]
    kept: list[str] = []
    try:
        with raw_path.open("r", encoding="utf-8", errors="replace") as source:
            for line in source:
                fields = line.rstrip().split()
                if not fields or not process_pattern.fullmatch(fields[-1]):
                    continue
                sanitized = sanitize_trace_line(line, roots)
                if re.search(r"(?:/System/Volumes/Data)?/Users/[^/\s]+", sanitized):
                    raise TraceSetupError("trace-redaction")
                if re.search(r"(?<![A-Za-z0-9_])(?:/private)?/var/folders/[^\s]+", sanitized):
                    raise TraceSetupError("trace-redaction")
                kept.append(sanitized)
    except OSError:
        raise TraceSetupError("trace-read") from None
    return kept


def summarize_trace(rows: list[str]) -> dict[str, Any]:
    """Summarizes operation names and normalized paths associated with write-like filesystem events."""
    operation_counts: Counter[str] = Counter()
    process_instances: set[str] = set()
    write_paths: set[str] = set()
    write_count = 0
    duration_pattern = re.compile(r"^[0-9]+\.[0-9]{6}$")
    for line in rows:
        fields = line.split()
        operation = fields[1] if len(fields) > 1 else "unknown"
        operation_counts[operation] += 1
        if fields:
            process_instances.add(fields[-1])
        if operation.lower() not in WRITE_LIKE_OPERATIONS:
            continue
        write_count += 1
        duration_index = next(
            (index for index in range(len(fields) - 2, 1, -1) if duration_pattern.fullmatch(fields[index])),
            len(fields) - 1,
        )
        event_fields = fields[2:duration_index]
        path_start = next(
            (index for index, field in enumerate(event_fields)
             if field.startswith("/") or any(field.startswith(marker) for marker in PATH_MARKERS)),
            None,
        )
        if path_start is not None:
            write_paths.add(" ".join(event_fields[path_start:]))
    return {
        "operation_counts": dict(sorted(operation_counts.items())),
        "attributed_process_instances": sorted(process_instances),
        "write_like_event_count": write_count,
        "write_like_paths": sorted(write_paths)[:200],
        "write_like_paths_truncated": len(write_paths) > 200,
    }


def parse_child_json(output: bytes) -> dict[str, Any] | None:
    """Extracts one metadata-only JSON result from the child without retaining raw output."""
    text = output.decode("utf-8", errors="replace")
    allowed = {"status", "evidence", "failure_stage", "bundle_id", "bundle_version", "executable_sha256"}
    for line in reversed(text.splitlines()):
        try:
            value = json.loads(line)
        except (json.JSONDecodeError, TypeError):
            continue
        if isinstance(value, dict):
            return {key: value[key] for key in sorted(allowed) if key in value}
    return None


def read_child_run_record(result: dict[str, Any] | None) -> dict[str, Any] | None:
    """Reads only safe app-exit metadata from an audio-smoke record inside its expected evidence subtree."""
    if not result or not isinstance(result.get("evidence"), str):
        return None
    relative = Path(result["evidence"])
    expected_root = SMOKE_EVIDENCE_ROOT.resolve()
    if relative.is_absolute() or ".." in relative.parts:
        return None
    candidate_path = ROOT / relative
    if candidate_path.is_symlink():
        return None
    candidate = candidate_path.resolve()
    try:
        candidate.relative_to(expected_root)
    except ValueError:
        return None
    if candidate.is_symlink() or not candidate.is_file() or candidate.stat().st_size > 2 * 1024 * 1024:
        return None
    try:
        record = json.loads(candidate.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None
    if not isinstance(record, dict):
        return None
    app = record.get("app")
    if not isinstance(app, dict):
        return {"smoke_status": record.get("status"), "failure_stage": record.get("failure_stage")}
    safe_app = {
        key: app[key]
        for key in (
            "pid", "bundle_id", "bundle_version", "short_version", "executable_sha256",
            "launchservices_bundle_path_match", "minimum_liveness_seconds", "observed_liveness_seconds",
            "alive_before_quit", "normal_quit", "launcher_termination_seconds",
        )
        if key in app
    }
    return {"smoke_status": record.get("status"), "app": safe_app}


def normal_quit_observed(child_run: dict[str, Any] | None) -> bool:
    """Accepts only the normal-quit boolean recorded by the existing audio-smoke app record."""
    app = child_run.get("app") if isinstance(child_run, dict) else None
    return isinstance(app, dict) and app.get("normal_quit") is True


def run_child(bundle: Path, scratch: Path) -> tuple[int | None, bool, bytes]:
    """Runs the existing audio GUI smoke under a 180-second cap and returns only private buffered output."""
    output_path = scratch / "audio-smoke-output.raw"
    output_path.touch(mode=0o600)
    output_stream = output_path.open("wb")
    try:
        child = subprocess.Popen(
            [sys.executable, str(SMOKE_SCRIPT), "--bundle", str(bundle)],
            stdin=subprocess.DEVNULL,
            stdout=output_stream,
            stderr=subprocess.STDOUT,
            start_new_session=True,
            close_fds=True,
        )
    except OSError:
        output_stream.close()
        raise TraceSetupError("audio-smoke-start") from None
    timed_out = False
    try:
        try:
            child.wait(timeout=MAX_CHILD_SECONDS)
        except subprocess.TimeoutExpired:
            timed_out = True
            try:
                child.send_signal(signal.SIGINT)
                child.wait(timeout=10)
            except subprocess.TimeoutExpired:
                child.terminate()
                try:
                    child.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    child.kill()
                    child.wait(timeout=2)
        return_code = child.returncode
    finally:
        if child.poll() is None:
            child.terminate()
            try:
                child.wait(timeout=2)
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait(timeout=2)
        output_stream.close()
    try:
        output = output_path.read_bytes()
    except OSError:
        output = b""
    return return_code, timed_out, output[:2 * 1024 * 1024]


def write_json(path: Path, value: dict[str, Any]) -> None:
    """Writes one sorted JSON evidence record with mode 0600."""
    path.write_text(json.dumps(value, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    path.chmod(0o600)


def write_trace(path: Path, rows: list[str]) -> None:
    """Writes sanitized process-attributed rows only, with mode 0600."""
    path.write_text("\n".join(rows) + ("\n" if rows else ""), encoding="utf-8")
    path.chmod(0o600)


def noninteractive_sudo_ready() -> bool:
    """Checks the already-authorized noninteractive sudo path without prompting or exposing output."""
    try:
        result = subprocess.run(
            ["/usr/bin/sudo", "-n", "true"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
            timeout=5,
        )
    except (OSError, subprocess.SubprocessError):
        return False
    return result.returncode == 0


def main() -> int:
    """Validates one exact app, traces the synthetic smoke, and retains only sanitized metadata."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bundle", required=True, type=Path,
                        help="Absolute path to the exact ForgetfulChat.app bundle.")
    args = parser.parse_args()
    os.umask(0o077)
    if platform.system() != "Darwin":
        parser.error("this wrapper requires macOS")
    started = datetime.now(timezone.utc).isoformat()
    run_started = time.monotonic()
    evidence: Path | None = None
    evidence_relative = "unavailable"
    scratch: Path | None = None
    raw_path: Path | None = None
    raw_handle: Any = None
    tracer: subprocess.Popen[bytes] | None = None
    bundle_metadata: dict[str, Any] = {}
    child_returncode: int | None = None
    child_timed_out = False
    child_output = b""
    child_result: dict[str, Any] | None = None
    setup_failure: str | None = None
    trace_status = "not_started"
    trace_stopped = True
    tracer_returncode: int | None = None
    rows: list[str] = []
    try:
        bundle, executable, bundle_metadata = inspect_bundle(args.bundle)
        evidence, evidence_relative = create_evidence_directory()
        scratch = Path(tempfile.mkdtemp(prefix="forgetfulchat-audio-trace-"))
        scratch.chmod(0o700)
        raw_path = scratch / "fs-usage.raw"
        raw_handle = raw_path.open("wb")
        os.chmod(raw_path, 0o600)
        if not noninteractive_sudo_ready():
            raise TraceSetupError("noninteractive-tracing-privilege")
        try:
            tracer = subprocess.Popen(
                ["/usr/bin/sudo", "-n", "/usr/bin/fs_usage", "-w", "-f", "filesys", PROCESS_NAME],
                stdin=subprocess.DEVNULL,
                stdout=raw_handle,
                stderr=subprocess.STDOUT,
                close_fds=True,
            )
        except OSError:
            raise TraceSetupError("trace-start") from None
        time.sleep(TRACE_STARTUP_SECONDS)
        if tracer.poll() is not None:
            raise TraceSetupError("trace-start")
        trace_status = "capturing"
        child_returncode, child_timed_out, child_output = run_child(bundle, scratch)
        child_result = parse_child_json(child_output)
    except TraceSetupError as error:
        setup_failure = error.stage
    except (OSError, subprocess.SubprocessError, ValueError):
        setup_failure = "wrapper-runtime"
    finally:
        trace_stopped, tracer_returncode = stop_trace(tracer)
        if raw_handle is not None:
            try:
                raw_handle.flush()
                raw_handle.close()
            except OSError:
                pass
        if raw_path is not None and raw_path.exists() and bundle_metadata and scratch is not None:
            try:
                rows = attributed_rows(raw_path, args.bundle.resolve(), scratch)
                trace_status = "observed" if rows else "unverified_no_app_attributed_rows"
                if not trace_stopped:
                    trace_status = "trace_process_did_not_stop"
            except TraceSetupError:
                trace_status = "unavailable"
        elif trace_status == "capturing":
            trace_status = "unavailable"

    if evidence is None:
        try:
            evidence, evidence_relative = create_evidence_directory()
        except TraceSetupError:
            evidence = None
    summary = summarize_trace(rows)
    child_run = read_child_run_record(child_result)
    gui_exit_observed = normal_quit_observed(child_run)
    child_hash_matches = bool(
        child_result
        and child_result.get("executable_sha256") == bundle_metadata.get("executable_sha256")
    )
    child_smoke_passed = bool(child_result and child_result.get("status") == "passed")
    if child_timed_out:
        outcome = "audio_smoke_timeout"
    elif setup_failure:
        outcome = "blocked_before_audio_smoke"
    elif child_returncode != 0:
        outcome = "audio_smoke_failed"
    elif not child_smoke_passed:
        outcome = "unverified_audio_smoke_result"
    elif not child_hash_matches:
        outcome = "unverified_executable_hash"
    elif trace_status == "unverified_no_app_attributed_rows":
        outcome = "unverified_no_app_attributed_trace_rows"
    elif trace_status != "observed":
        outcome = "unverified_trace"
    elif not gui_exit_observed:
        outcome = "unverified_gui_exit"
    else:
        outcome = "audio_smoke_and_trace_observed"
    try:
        if evidence is not None:
            write_trace(evidence / "fs_usage.txt", rows)
            write_json(evidence / "trace-summary.json", {
                "status": trace_status,
                "process_filter": PROCESS_NAME,
                "app_attributed_rows": len(rows),
                **summary,
                "raw_trace_retained": False,
                "trace_process_stopped": trace_stopped,
                "tracer_returncode": tracer_returncode,
            })
            metadata = {
                "schema": "audio-trace-v1",
                "started_utc": started,
                "duration_seconds": round(time.monotonic() - run_started, 2),
                "host": {"os": platform.system(), "os_version": platform.mac_ver()[0] or "unavailable",
                         "architecture": platform.machine()},
                "bundle": bundle_metadata,
                "child": {
                    "command": f"python3 {SMOKE_SCRIPT.relative_to(ROOT)} --bundle <absolute bundle path>",
                    "bundle_argument_was_absolute": True,
                    "timeout_seconds": MAX_CHILD_SECONDS,
                    "timed_out": child_timed_out,
                    "returncode": child_returncode,
                    "result": child_result,
                    "executable_hash_matches": child_hash_matches,
                    "normal_quit_observed": gui_exit_observed,
                    "run_record": child_run,
                },
                "trace": {
                    "method": "fs_usage",
                    "process_filter": PROCESS_NAME,
                    "started_before_audio_smoke": tracer is not None,
                    "status": trace_status,
                    "app_attributed_rows": len(rows),
                    "raw_trace_retained": False,
                    "trace_process_stopped": trace_stopped,
                    "tracer_returncode": tracer_returncode,
                    "artifact": "fs_usage.txt",
                    "summary_artifact": "trace-summary.json",
                },
                "setup_failure_stage": setup_failure,
                "outcome": outcome,
                "scope_note": "Process-attributed filesystem trace only; not a full privacy matrix or proof of OS/provider erasure.",
            }
            write_json(evidence / "run.json", metadata)
    finally:
        if raw_path is not None:
            try:
                raw_path.unlink(missing_ok=True)
            except OSError:
                pass
        if scratch is not None:
            shutil.rmtree(scratch, ignore_errors=True)
    if child_timed_out:
        return 124
    if setup_failure:
        print(json.dumps({"status": "blocked", "stage": setup_failure,
                          "evidence": evidence_relative}, sort_keys=True), file=sys.stderr)
        return 2
    if child_returncode is None:
        return 2
    if child_returncode != 0:
        print(json.dumps({"status": "audio-smoke-failed", "audio_smoke_exit": child_returncode,
                          "trace_status": trace_status, "evidence": evidence_relative}, sort_keys=True))
        return child_returncode if child_returncode >= 0 else min(255, 128 - child_returncode)
    print(json.dumps({"status": outcome, "audio_smoke_exit": child_returncode,
                      "trace_status": trace_status, "app_attributed_rows": len(rows),
                      "evidence": evidence_relative}, sort_keys=True))
    return 0 if trace_status == "observed" and gui_exit_observed and child_smoke_passed and child_hash_matches else 3


if __name__ == "__main__":
    raise SystemExit(main())
