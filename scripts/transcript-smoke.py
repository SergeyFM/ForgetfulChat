#!/usr/bin/env python3
"""Run a bounded synthetic three-turn streaming and native-wheel transcript smoke."""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import errno
import fcntl
import hashlib
import http.server
import json
import os
from pathlib import Path
import platform
import plistlib
import re
import select
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
from typing import Any


ROOT = Path(__file__).resolve().parent.parent
DRIVER_SOURCE = ROOT / "scripts/transcript-smoke-driver.swift"
CHAT_FIXTURE = ROOT / "scripts/fixtures/gui-smoke-settings.json"
EVIDENCE_ROOT = ROOT / "docs/development/evidence/followup-20261122/scroll"
EXPECTED_BUNDLE_ID = "fm.sergey.ForgetfulChat"
CHAT_MODEL_ID = "synthetic-transcript-chat"
PROMPTS = (
    "TRANSCRIPT_SMOKE_PROMPT_ALPHA",
    "TRANSCRIPT_SMOKE_PROMPT_BETA",
    "TRANSCRIPT_SMOKE_PROMPT_GAMMA",
)
MARKER = "TRANSCRIPT_SCROLL_MARKER_ALPHA"
MAX_REQUEST_BYTES = 2 * 1024 * 1024
SLOW_CHUNK_COUNT = 38
SLOW_CHUNK_DELAY_SECONDS = 0.12
RUN_TIMEOUT_SECONDS = 180


class SmokeError(Exception):
    """A bounded, path-free stage error for the transcript GUI harness."""

    def __init__(self, stage: str):
        super().__init__(stage)
        self.stage = stage


def handle_termination(_signum: int, _frame: object) -> None:
    """Turns an external TERM into an exception so owned resources run cleanup."""
    raise SmokeError("interrupted")


def handle_deadline(_signum: int, _frame: object) -> None:
    """Raises the global time bound while preserving the normal cleanup path."""
    raise SmokeError("run-deadline")


class TranscriptJournal:
    """Stores only request order, byte counts, model/stream booleans and timing."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._requests: list[dict[str, Any]] = []
        self._overflowed = False
        self.first_started = threading.Event()
        self.first_chunk = threading.Event()
        self.all_completed = threading.Event()
        self._chunks_sent = 0

    def start(self, *, prompt_index: int, request_bytes: int, message_count: int,
              model_match: bool, stream: bool) -> int:
        """Adds one metadata-only request record and returns its 1-based sequence."""
        with self._lock:
            index = len(self._requests) + 1
            self._requests.append({
                "sequence": index,
                "prompt_index": prompt_index,
                "request_bytes": request_bytes,
                "message_count": message_count,
                "model_match": model_match,
                "stream": stream,
                "started_monotonic": time.monotonic(),
                "completed_monotonic": None,
                "chunks_sent": 0,
                "completed": False,
            })
            if len(self._requests) > 8:
                self._overflowed = True
        if index == 1:
            self.first_started.set()
        return index

    def chunk(self, sequence: int) -> None:
        """Records one emitted event count without retaining its text or bytes."""
        with self._lock:
            self._chunks_sent += 1
            if 1 <= sequence <= len(self._requests):
                self._requests[sequence - 1]["chunks_sent"] += 1
        if self._chunks_sent >= 2:
            self.first_chunk.set()

    def complete(self, sequence: int) -> None:
        """Marks a response as fully delivered and signals completion of all three turns."""
        with self._lock:
            if 1 <= sequence <= len(self._requests):
                self._requests[sequence - 1]["completed"] = True
                self._requests[sequence - 1]["completed_monotonic"] = time.monotonic()
            if sum(bool(item["completed"]) for item in self._requests) == 3:
                self.all_completed.set()

    def failed(self, sequence: int) -> None:
        """Stores only a failed-response boolean for an interrupted connection."""
        with self._lock:
            if 1 <= sequence <= len(self._requests):
                self._requests[sequence - 1]["completed"] = False

    def snapshot(self) -> tuple[list[dict[str, Any]], int, bool]:
        """Returns safe request summaries, total chunk count and overflow state."""
        with self._lock:
            return [dict(item) for item in self._requests], self._chunks_sent, self._overflowed


def response_segments(sequence: int) -> list[str]:
    """Creates a long synthetic answer whose first paragraph is a stable scroll marker."""
    segments = [f"{MARKER}: first stable paragraph for queued turn {sequence}.\n\n"]
    for index in range(1, SLOW_CHUNK_COUNT):
        segments.append(
            f"Paragraph {index:02d} for queued turn {sequence}. "
            "The response continues at a measured pace so the transcript grows while the reader scrolls. "
            "This synthetic line has enough words to wrap at normal chat width.\n\n"
        )
    return segments


class TranscriptMockHandler(http.server.BaseHTTPRequestHandler):
    """Accepts only bounded synthetic chat requests and streams slow Markdown without logging content."""

    journal: TranscriptJournal

    def log_message(self, _format: str, *_args: object) -> None:
        """Suppresses the standard HTTP log, which could include request paths or metadata."""
        return

    def do_POST(self) -> None:
        """Validates one chat request and streams its answer as delayed SSE deltas."""
        if self.path != "/v1/chat/completions":
            self.send_error(404)
            return
        request_length = self._request_length()
        if request_length is None or request_length > MAX_REQUEST_BYTES:
            self.send_error(413)
            return
        body = self.rfile.read(request_length)
        if len(body) != request_length:
            self.send_error(400)
            return
        try:
            payload = json.loads(body)
            messages = payload.get("messages", [])
            latest_user = next(item.get("content") for item in reversed(messages) if item.get("role") == "user")
            prompt_index = PROMPTS.index(latest_user)
            model_match = payload.get("model") == CHAT_MODEL_ID
            stream = payload.get("stream") is True
        except (ValueError, TypeError, StopIteration, AttributeError):
            prompt_index = -1
            model_match = stream = False
            messages = []
        sequence = self.journal.start(
            prompt_index=prompt_index,
            request_bytes=len(body),
            message_count=len(messages) if isinstance(messages, list) else 0,
            model_match=model_match,
            stream=stream,
        )
        if prompt_index < 0 or not model_match or not stream or sequence > len(PROMPTS):
            self.send_error(400)
            self.journal.failed(sequence)
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream; charset=utf-8")
        self.send_header("Cache-Control", "no-cache")
        self.send_header("Connection", "close")
        self.end_headers()
        try:
            self._write_event({"choices": [{"index": 0, "delta": {"role": "assistant"}, "finish_reason": None}]})
            self.journal.chunk(sequence)
            for segment in response_segments(sequence):
                self._write_event({"choices": [{"index": 0, "delta": {"content": segment}, "finish_reason": None}]})
                self.journal.chunk(sequence)
                time.sleep(SLOW_CHUNK_DELAY_SECONDS)
            self._write_event({"choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]})
            self._write_bytes(b"data: [DONE]\n\n")
            self.wfile.flush()
            self.journal.complete(sequence)
        except (BrokenPipeError, ConnectionResetError, OSError):
            self.journal.failed(sequence)

    def _request_length(self) -> int | None:
        """Returns a positive, bounded Content-Length without preserving its raw value."""
        raw = self.headers.get("Content-Length")
        if raw is None or not raw.isascii() or not raw.isdecimal() or len(raw) > 10:
            return None
        return int(raw)

    def _write_event(self, event: dict[str, Any]) -> None:
        """Encodes one synthetic SSE event and immediately flushes it to preserve slow streaming."""
        payload = json.dumps(event, separators=(",", ":")).encode("utf-8")
        self._write_bytes(b"data: " + payload + b"\n\n")
        self.wfile.flush()

    def _write_bytes(self, data: bytes) -> None:
        """Writes only generated mock bytes to the current response socket."""
        self.wfile.write(data)


class BoundedTranscriptServer(http.server.ThreadingHTTPServer):
    """Limits concurrent mock connections so a faulty app cannot exhaust the test process."""

    daemon_threads = True
    allow_reuse_address = False

    def __init__(self, address: tuple[str, int], journal: TranscriptJournal):
        self._slots = threading.BoundedSemaphore(8)
        handler = type("BoundTranscriptMockHandler", (TranscriptMockHandler,), {"journal": journal})
        super().__init__(address, handler)

    def process_request(self, request: socket.socket, client_address: tuple[str, int]) -> None:
        """Rejects excess concurrent request threads instead of allocating without bound."""
        if not self._slots.acquire(blocking=False):
            request.close()
            return
        try:
            super().process_request(request, client_address)
        except BaseException:
            self._slots.release()
            raise

    def process_request_thread(self, request: socket.socket, client_address: tuple[str, int]) -> None:
        """Releases one mock worker slot after its HTTP handler exits."""
        try:
            super().process_request_thread(request, client_address)
        finally:
            self._slots.release()


def settings_payload(port: int) -> bytes:
    """Creates a private synthetic config with one chat provider and three known model prompts."""
    settings = json.loads(CHAT_FIXTURE.read_text(encoding="utf-8"))
    provider = settings["providers"][0]
    provider["id"] = "D2D6E61C-43EC-421E-9811-7A04E1505D11"
    provider["name"] = "Synthetic transcript chat"
    provider["baseURL"] = f"http://127.0.0.1:{port}/v1"
    provider["models"] = [{
        "id": CHAT_MODEL_ID, "name": "Synthetic transcript chat", "chat": "supported",
        "vision": "unsupported", "imageGeneration": "unsupported", "isManual": True,
    }]
    provider["selectedModelID"] = CHAT_MODEL_ID
    provider["imageActionMode"] = "disabled"
    provider["chatTotalTimeoutSeconds"] = 30
    settings["providers"] = [provider]
    settings["defaultChatProviderID"] = provider["id"]
    settings["behavior"]["quitConfirm"] = False
    settings.pop("imageProvider", None)
    settings.pop("additionalImageProviders", None)
    settings.pop("defaultImageProviderID", None)
    settings.pop("audioProviders", None)
    settings.pop("defaultTTSProviderID", None)
    settings.pop("defaultSTTProviderID", None)
    return (json.dumps(settings, sort_keys=True, indent=2) + "\n").encode("utf-8")


def parse_bundle(raw: Path) -> tuple[Path, dict[str, Any]]:
    """Validates an absolute exact app bundle and records only identity/version/executable hash."""
    if not raw.is_absolute() or raw.is_symlink() or not raw.is_dir():
        raise SmokeError("bundle-path")
    bundle = raw.resolve(strict=True)
    info_path = bundle / "Contents/Info.plist"
    if info_path.is_symlink() or not info_path.is_file() or info_path.stat().st_size > 1024 * 1024:
        raise SmokeError("bundle-info")
    try:
        info = plistlib.loads(info_path.read_bytes())
    except (OSError, plistlib.InvalidFileException):
        raise SmokeError("bundle-info") from None
    executable_name = info.get("CFBundleExecutable")
    if not isinstance(executable_name, str) or not executable_name or "/" in executable_name:
        raise SmokeError("bundle-executable-name")
    executable = bundle / "Contents/MacOS" / executable_name
    if executable.is_symlink() or not executable.is_file() or not os.access(executable, os.X_OK):
        raise SmokeError("bundle-executable")
    if info.get("CFBundleIdentifier") != EXPECTED_BUNDLE_ID:
        raise SmokeError("bundle-identifier")
    digest = hashlib.sha256()
    with executable.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    metadata = {
        "bundle_name": bundle.name,
        "bundle_id": EXPECTED_BUNDLE_ID,
        "bundle_version": str(info.get("CFBundleVersion", "unknown")),
        "short_version": str(info.get("CFBundleShortVersionString", "unknown")),
        "executable_sha256": digest.hexdigest(),
        "bundle_argument_was_absolute": True,
    }
    return bundle, metadata


def compile_driver(work: Path) -> Path:
    """Compiles the native driver into a private temporary output and module-cache directory."""
    sdk_result = subprocess.run(["xcrun", "--show-sdk-path"], capture_output=True, text=True, check=False, timeout=15)
    if sdk_result.returncode != 0 or not sdk_result.stdout.strip() or not Path(sdk_result.stdout.strip()).is_dir():
        raise SmokeError("sdk-selection")
    module_cache = work / "swift-modules"
    module_cache.mkdir(mode=0o700)
    driver = work / "transcript-smoke-driver"
    result = subprocess.run(
        ["swiftc", "-parse-as-library", "-sdk", sdk_result.stdout.strip(),
         "-module-cache-path", str(module_cache), str(DRIVER_SOURCE), "-o", str(driver)],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False, timeout=90,
    )
    if result.returncode != 0:
        raise SmokeError("driver-compile")
    return driver


def driver_json(driver: Path, *arguments: str, env: dict[str, str] | None = None,
                input_text: str | None = None, timeout: float = 12) -> dict[str, Any]:
    """Runs one driver action and parses its single metadata-only JSON result."""
    result = subprocess.run(
        [str(driver), *arguments], input=input_text, text=True,
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, env=env, check=False, timeout=timeout,
    )
    if result.returncode != 0:
        stage = "unknown"
        try:
            failure = json.loads(result.stdout.strip().splitlines()[-1])
            candidate = failure.get("stage", "unknown")
            if isinstance(candidate, str) and re.fullmatch(r"[a-z0-9-]{1,80}", candidate):
                stage = candidate
        except (ValueError, IndexError, AttributeError):
            pass
        raise SmokeError(f"driver-{arguments[0] if arguments else 'action'}-{stage}")
    try:
        value = json.loads(result.stdout.strip().splitlines()[-1])
    except (ValueError, IndexError):
        raise SmokeError("driver-json") from None
    if not isinstance(value, dict):
        raise SmokeError("driver-json-shape")
    if value.get("event") == "FAIL":
        raise SmokeError(f"driver-{arguments[0] if arguments else 'action'}-{value.get('stage', 'unknown')}")
    return value


def require_console_account() -> dict[str, Any]:
    """Requires this non-root process to own the active macOS console session."""
    uid = os.getuid()
    if uid == 0:
        raise SmokeError("console-account-root")
    try:
        console_uid = Path("/dev/console").stat().st_uid
    except OSError:
        raise SmokeError("console-account-unavailable") from None
    if console_uid != uid:
        raise SmokeError("console-account-mismatch")
    return {"process_uid_matches_active_console": True}


def require_no_existing_app(uid: int) -> None:
    """Refuses to automate an unrelated same-account ForgetfulChatApp process."""
    result = subprocess.run(["pgrep", "-x", "-u", str(uid), "ForgetfulChatApp"],
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                            check=False, timeout=5)
    if result.returncode != 1:
        raise SmokeError("existing-app-process")


def snapshot_home(home: Path) -> dict[str, tuple[int, int]]:
    """Counts only relative file names, byte sizes and modes beneath the private test home."""
    result: dict[str, tuple[int, int]] = {}
    for current, directories, files in os.walk(home, followlinks=False):
        directories[:] = [name for name in directories if not (Path(current) / name).is_symlink()]
        for name in files:
            item = Path(current) / name
            try:
                info = item.lstat()
                if item.is_file() and not item.is_symlink():
                    result[item.relative_to(home).as_posix()] = (info.st_size, info.st_mode & 0o777)
            except OSError:
                continue
    return result


def start_server(journal: TranscriptJournal) -> tuple[BoundedTranscriptServer, threading.Thread, int]:
    """Starts the only mock HTTP server on an ephemeral IPv4 loopback port."""
    server = BoundedTranscriptServer(("127.0.0.1", 0), journal)
    thread = threading.Thread(target=server.serve_forever, name="transcript-smoke-mock", daemon=True)
    thread.start()
    return server, thread, int(server.server_address[1])


def write_settings(home: Path, port: int) -> tuple[Path, bytes]:
    """Writes one synthetic settings file with 0600 permissions inside the private test home."""
    support = home / "Library/Application Support/ForgetfulChat"
    support.mkdir(mode=0o700, parents=True)
    config = support / "config.json"
    payload = settings_payload(port)
    descriptor = os.open(config, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(descriptor, "wb") as stream:
        stream.write(payload)
        stream.flush()
        os.fsync(stream.fileno())
    return config, payload


def read_launch_event(process: subprocess.Popen[str], timeout: float) -> dict[str, Any]:
    """Reads the launcher's first JSON event under a fixed deadline without dumping its path."""
    if process.stdout is None:
        raise SmokeError("launcher-pipe")
    ready, _, _ = select.select([process.stdout], [], [], timeout)
    if not ready:
        raise SmokeError("launch-timeout")
    try:
        value = json.loads(process.stdout.readline())
    except (ValueError, OSError):
        raise SmokeError("launch-json") from None
    if not isinstance(value, dict) or value.get("event") != "LAUNCH":
        raise SmokeError("launch-event")
    return value


def driver_inspect(driver: Path, pid: int, env: dict[str, str]) -> dict[str, Any]:
    """Returns the native driver's scroll and row geometry metadata."""
    return driver_json(driver, "inspect", str(pid), env=env, timeout=12)


def wait_for_state(driver: Path, pid: int, env: dict[str, str], predicate: Any,
                   seconds: float, stage: str) -> dict[str, Any]:
    """Polls one metadata-only native state until a predicate or a bounded timeout."""
    deadline = time.monotonic() + seconds
    last: dict[str, Any] = {}
    while time.monotonic() < deadline:
        last = driver_inspect(driver, pid, env)
        if predicate(last):
            return last
        time.sleep(0.12)
    raise SmokeError(stage)


def preflight(driver: Path, bundle_metadata: dict[str, Any] | None = None) -> dict[str, Any]:
    """Checks active console and existing Accessibility/post-event access without requesting permission."""
    account = require_console_account()
    permissions = driver_json(driver, "preflight", timeout=10)
    if permissions.get("accessibility") is not True or permissions.get("wheel_event_posting") is not True:
        raise SmokeError("gui-permissions")
    return {"console_account": account, "permissions": permissions, "bundle": bundle_metadata or {}}


def verify_mock(journal: TranscriptJournal, server: BoundedTranscriptServer) -> dict[str, Any]:
    """Checks three sequential requests, ordered prompts and growing context without exposing text."""
    requests, chunks, overflowed = journal.snapshot()
    if overflowed or len(requests) != 3:
        raise SmokeError("mock-request-count")
    if [item["prompt_index"] for item in requests] != [0, 1, 2]:
        raise SmokeError("mock-prompt-order")
    if not all(item["model_match"] and item["stream"] and item["completed"] for item in requests):
        raise SmokeError("mock-request-validation")
    if not all(requests[index]["message_count"] < requests[index + 1]["message_count"] for index in range(2)):
        raise SmokeError("mock-context-order")
    if not all(requests[index]["completed_monotonic"] <= requests[index + 1]["started_monotonic"]
               for index in range(2)):
        raise SmokeError("mock-sequential-dispatch")
    return {"chat_requests": 3, "prompt_order_match": True, "model_match": True,
            "streaming_requests": 3, "context_counts_increased": True,
            "sequential_dispatch": True, "sse_chunks": chunks}


def execute_run(bundle: Path, bundle_metadata: dict[str, Any], driver: Path,
                evidence_dir: Path) -> dict[str, Any]:
    """Launches a private synthetic chat, queues three turns, and verifies real wheel-based scroll behavior."""
    account = require_console_account()
    require_no_existing_app(os.getuid())
    journal = TranscriptJournal()
    server, server_thread, port = start_server(journal)
    home_context = tempfile.TemporaryDirectory(prefix="forgetfulchat-transcript-home-")
    home = Path(home_context.name)
    os.chmod(home, 0o700)
    launcher: subprocess.Popen[str] | None = None
    app_pid: int | None = None
    config_path: Path | None = None
    config_bytes: bytes | None = None
    before: dict[str, tuple[int, int]] = {}
    home_after: dict[str, tuple[int, int]] = {}
    launcher_termination: dict[str, Any] | None = None
    actions: dict[str, Any] = {}
    try:
        config_path, config_bytes = write_settings(home, port)
        app_environment = dict(os.environ)
        app_environment["HOME"] = str(home)
        app_environment["CFFIXED_USER_HOME"] = str(home)
        support_result = subprocess.run([str(driver), "support-path"], env=app_environment,
                                        capture_output=True, text=True, check=False, timeout=8)
        expected_support = str(home / "Library/Application Support")
        if support_result.returncode != 0 or support_result.stdout.strip() != expected_support:
            raise SmokeError("temporary-support-path")
        before = snapshot_home(home)
        launcher = subprocess.Popen([str(driver), "launch", str(bundle), str(home)],
                                    stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                    text=True, bufsize=1)
        launch = read_launch_event(launcher, 25)
        app_pid = int(launch.get("pid", 0))
        if app_pid <= 0 or launch.get("bundle_id_matches") is not True or launch.get("bundle_path_matches") is not True:
            raise SmokeError("launch-bundle-match")

        first_send = driver_json(driver, "submit-new", str(app_pid), env=app_environment,
                                 input_text=PROMPTS[0], timeout=18)
        if first_send.get("event") != "SUBMIT_NEW" or not first_send.get("send_pressed"):
            raise SmokeError("first-send")
        if not journal.first_started.wait(18) or not journal.first_chunk.wait(8):
            raise SmokeError("first-stream-timeout")
        second_send = driver_json(driver, "submit-queued", str(app_pid), env=app_environment,
                                  input_text=PROMPTS[1], timeout=12)
        third_send = driver_json(driver, "submit-queued", str(app_pid), env=app_environment,
                                 input_text=PROMPTS[2], timeout=12)
        if second_send.get("event") != "SUBMIT_QUEUED" or third_send.get("event") != "SUBMIT_QUEUED":
            raise SmokeError("queued-sends")
        queue_snapshot, _, _ = journal.snapshot()
        if len(queue_snapshot) != 1:
            raise SmokeError("requests-not-queued")

        marker_ready = wait_for_state(driver, app_pid, app_environment,
                                      lambda state: state.get("marker_found") is True,
                                      12, "stable-row-not-accessible")
        wheel_up = driver_json(driver, "wheel", str(app_pid), "up", "12",
                                env=app_environment, timeout=10)
        if wheel_up.get("posted_at_transcript") is not True:
            raise SmokeError("wheel-up-not-posted")
        paused = wait_for_state(driver, app_pid, app_environment,
                                lambda state: state.get("jump_button_visible") is True,
                                5, "manual-scroll-not-paused")
        marker_before = paused.get("marker_delta_y")
        if not paused.get("marker_visible") or not isinstance(marker_before, (int, float)):
            raise SmokeError("manual-scroll-marker-not-visible")
        chunks_before = journal.snapshot()[1]
        time.sleep(0.6)
        paused_after_stream = driver_inspect(driver, app_pid, app_environment)
        chunks_after = journal.snapshot()[1]
        marker_after = paused_after_stream.get("marker_delta_y")
        if chunks_after <= chunks_before or paused_after_stream.get("jump_button_visible") is not True or \
                paused_after_stream.get("marker_visible") is not True or not isinstance(marker_after, (int, float)) or \
                abs(float(marker_after) - float(marker_before)) > 2.0:
            raise SmokeError("manual-pause-not-sticky")

        driver_json(driver, "wheel", str(app_pid), "momentum-down", "8",
                    env=app_environment, timeout=10)
        time.sleep(0.3)
        momentum_state = driver_inspect(driver, app_pid, app_environment)
        if momentum_state.get("jump_button_visible") is not True:
            raise SmokeError("momentum-rearmed-follow")

        jump_result = driver_json(driver, "jump", str(app_pid), env=app_environment, timeout=10)
        if jump_result.get("follow_resumed") is not True:
            raise SmokeError("jump-to-latest")
        jump_state = wait_for_state(driver, app_pid, app_environment,
                                    lambda state: state.get("jump_button_visible") is False,
                                    5, "jump-position-not-bottom")
        if isinstance(jump_state.get("vertical_scroll_ratio"), (int, float)) and \
                float(jump_state["vertical_scroll_ratio"]) < 0.97:
            raise SmokeError("jump-scrollbar-not-bottom")

        if not journal.all_completed.wait(55):
            raise SmokeError("all-turns-timeout")
        mock_summary = verify_mock(journal, server)

        # Return to a paused position, then use actual discrete wheel events to reach and settle at bottom.
        driver_json(driver, "wheel", str(app_pid), "up", "8", env=app_environment, timeout=10)
        wait_for_state(driver, app_pid, app_environment,
                       lambda state: state.get("jump_button_visible") is True,
                       5, "second-manual-pause")
        driver_json(driver, "wheel", str(app_pid), "down", "40", env=app_environment, timeout=12)
        bottom_state = wait_for_state(driver, app_pid, app_environment,
                                      lambda state: state.get("jump_button_visible") is False,
                                      5, "downward-wheel-did-not-reach-bottom")
        if isinstance(bottom_state.get("vertical_scroll_ratio"), (int, float)) and \
                float(bottom_state["vertical_scroll_ratio"]) < 0.97:
            raise SmokeError("downward-scrollbar-not-bottom")
        time.sleep(0.35)
        settled_state = driver_inspect(driver, app_pid, app_environment)
        if settled_state.get("jump_button_visible") is not False:
            raise SmokeError("bottom-follow-not-stable")
        first_ratio = bottom_state.get("vertical_scroll_ratio")
        second_ratio = settled_state.get("vertical_scroll_ratio")
        if isinstance(first_ratio, (int, float)) and isinstance(second_ratio, (int, float)) and \
                abs(float(first_ratio) - float(second_ratio)) > 0.02:
            raise SmokeError("bottom-position-drift")

        screenshot = driver_json(driver, "screenshot", str(app_pid), str(evidence_dir / "transcript-window.png"), env=app_environment, timeout=12)
        actions["owned_window_screenshot"] = screenshot.get("written") is True
        if not process_is_alive(app_pid):
            raise SmokeError("app-exited-before-quit")
        quit_result = driver_json(driver, "quit", str(app_pid), env=app_environment, timeout=12)
        if quit_result.get("event") != "QUIT_ACTION":
            raise SmokeError("normal-quit-action")
        if launcher is None:
            raise SmokeError("launcher-missing")
        try:
            output, _ = launcher.communicate(timeout=25)
        except subprocess.TimeoutExpired:
            raise SmokeError("normal-quit-timeout") from None
        terminal = [json.loads(line) for line in output.splitlines() if line.startswith("{")]
        launcher_termination = next((item for item in terminal if item.get("event") == "TERMINATED"), None)
        if launcher.returncode != 0 or launcher_termination is None or int(launcher_termination.get("pid", -1)) != app_pid:
            raise SmokeError("normal-quit-observation")
        if config_path.read_bytes() != config_bytes:
            raise SmokeError("settings-mutated")
        home_after = snapshot_home(home)
        return {
            "status": "passed",
            "host": {"os": operating_system(), "console_account": account},
            "app": {
                "pid": app_pid,
                "bundle_name": bundle_metadata["bundle_name"],
                "bundle_id": bundle_metadata["bundle_id"],
                "bundle_version": bundle_metadata["bundle_version"],
                "short_version": bundle_metadata["short_version"],
                "executable_sha256": bundle_metadata["executable_sha256"],
                "bundle_path_matched": True,
                "normal_quit": True,
                "launcher_termination_seconds": launcher_termination.get("elapsed_seconds"),
            },
            "actions": {
                "three_prompts_submitted": True,
                "queued_while_first_stream_active": True,
                "transcript_scroll_view_observed": marker_ready.get("transcript_found") is True,
                "wheel_up_paused_follow": True,
                "marker_position_stable_while_streaming": True,
                "momentum_only_down_did_not_rearm": True,
                "jump_to_latest_reached_bottom": True,
                "discrete_wheel_down_reached_bottom": True,
                "bottom_settled_without_drift": True,
            },
            "scroll_observations": {
                "scrollbar_ratio_after_jump": jump_state.get("vertical_scroll_ratio"),
                "marker_delta_y_before_stream_growth": marker_before,
                "marker_delta_y_after_stream_growth": marker_after,
                "scrollbar_ratio_after_downward_wheel": first_ratio,
                "scrollbar_ratio_after_settle": second_ratio,
                "transcript_view_size": [paused.get("transcript_width"), paused.get("transcript_height")],
            },
            "mock": mock_summary,
            "temporary_home": {
                "file_count_before": len(before),
                "file_count_after": len(home_after),
                "settings_unchanged": True,
                "removed_after_run": not home.exists(),
            },
        }
    finally:
        if launcher is not None and launcher.poll() is None:
            if app_pid is not None and process_is_alive(app_pid):
                try:
                    driver_json(driver, "quit", str(app_pid), env={
                        **os.environ, "HOME": str(home), "CFFIXED_USER_HOME": str(home)
                    }, timeout=8)
                except (SmokeError, OSError, subprocess.SubprocessError):
                    pass
                time.sleep(0.5)
                if process_is_alive(app_pid):
                    try:
                        os.kill(app_pid, signal.SIGTERM)
                    except ProcessLookupError:
                        pass
            try:
                launcher.wait(timeout=5)
            except subprocess.TimeoutExpired:
                launcher.terminate()
                launcher.wait(timeout=5)
            if launcher.stdout is not None:
                launcher.stdout.close()
        home_after = snapshot_home(home) if home.exists() else home_after
        server.shutdown()
        server.server_close()
        server_thread.join(timeout=2)
        home_context.cleanup()


def process_is_alive(pid: int) -> bool:
    """Checks only the recorded app PID, without enumerating or signaling other processes."""
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        return True


def operating_system() -> dict[str, str]:
    """Returns public macOS product/build and architecture metadata."""
    def read(option: str) -> str:
        result = subprocess.run(["sw_vers", option], capture_output=True, text=True, check=False, timeout=5)
        return result.stdout.strip() if result.returncode == 0 else "unavailable"
    return {"product": read("-productName"), "version": read("-productVersion"),
            "build": read("-buildVersion"), "architecture": platform.machine()}


def create_evidence_directory() -> Path:
    """Creates one private, unique follow-up evidence directory without overwriting prior runs."""
    EVIDENCE_ROOT.mkdir(mode=0o700, parents=True, exist_ok=True)
    timestamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    destination = EVIDENCE_ROOT / f"run-{timestamp}-{os.getpid()}"
    destination.mkdir(mode=0o700)
    return destination


def validate_mock() -> dict[str, Any]:
    """Self-checks the loopback route with synthetic requests without opening the app."""
    journal = TranscriptJournal()
    server, thread, port = start_server(journal)
    try:
        body = json.dumps({"model": CHAT_MODEL_ID, "stream": True,
                           "messages": [{"role": "user", "content": PROMPTS[0]}]}).encode("utf-8")
        request = __import__("urllib.request", fromlist=["Request"]).Request(
            f"http://127.0.0.1:{port}/v1/chat/completions", data=body,
            headers={"Content-Type": "application/json"}, method="POST")
        with __import__("urllib.request", fromlist=["urlopen"]).urlopen(request, timeout=10) as response:
            content = response.read(MAX_REQUEST_BYTES)
            if response.status != 200 or response.headers.get_content_type() != "text/event-stream":
                raise SmokeError("mock-self-check-response")
        requests, chunks, overflowed = journal.snapshot()
        if overflowed or len(requests) != 1 or not requests[0]["completed"] or chunks < 3 or \
                MARKER.encode("utf-8") not in content or b"data: [DONE]" not in content:
            raise SmokeError("mock-self-check-content")
        return {"route": "passed", "synthetic_stream": True, "request_body_logged": False,
                "sse_chunks": chunks, "loopback_port": "ephemeral-and-closed"}
    except (OSError, ValueError):
        raise SmokeError("mock-self-check") from None
    finally:
        server.shutdown()
        server.server_close()
        thread.join(timeout=2)
        probe = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        probe.settimeout(1)
        try:
            if probe.connect_ex(("127.0.0.1", port)) != errno.ECONNREFUSED:
                raise SmokeError("mock-port-cleanup")
        finally:
            probe.close()


def main() -> int:
    """Validates the harness or executes one explicitly supplied app bundle under a fixed deadline."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bundle", type=Path, help="Absolute path to the exact ForgetfulChat.app bundle.")
    parser.add_argument("--validate-harness", action="store_true",
                        help="Compile the native driver and self-check the local mock without launching an app.")
    parser.add_argument("--preflight-only", action="store_true",
                        help="Check console/Accessibility/post-event access without launching the app.")
    args = parser.parse_args()
    if args.validate_harness and args.preflight_only:
        parser.error("--validate-harness cannot be combined with --preflight-only")
    if args.bundle is None and not (args.validate_harness or args.preflight_only):
        parser.error("--bundle is required unless --validate-harness or --preflight-only is set")
    os.umask(0o077)
    signal.signal(signal.SIGTERM, handle_termination)
    signal.signal(signal.SIGALRM, handle_deadline)
    try:
        with tempfile.TemporaryDirectory(prefix="forgetfulchat-transcript-driver-") as temporary:
            work = Path(temporary)
            os.chmod(work, 0o700)
            driver = compile_driver(work)
            if args.validate_harness:
                mock = validate_mock()
                print(json.dumps({"status": "passed", "driver_compiled": True,
                                  "mock": mock, "gui_launched": False}, sort_keys=True))
                return 0
            if args.preflight_only:
                result = preflight(driver)
                print(json.dumps({"status": "passed", "gui_launched": False,
                                  "host": {"os": operating_system()}, **result}, sort_keys=True))
                return 0
            if args.bundle is None:
                raise SmokeError("bundle-path")
            bundle, metadata = parse_bundle(args.bundle)
            require_console_account()
            evidence_dir = create_evidence_directory()
            lock_path = Path(tempfile.gettempdir()) / "forgetfulchat-transcript-smoke.lock"
            with lock_path.open("a") as lock_file:
                try:
                    fcntl.flock(lock_file.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
                except BlockingIOError:
                    raise SmokeError("concurrent-transcript-smoke") from None
                record: dict[str, Any] = {
                    "started_utc": datetime.now(timezone.utc).isoformat(),
                    "status": "failed",
                    "bundle": metadata,
                }
                try:
                    record["preflight"] = preflight(driver, metadata)
                    signal.alarm(RUN_TIMEOUT_SECONDS)
                    result = execute_run(bundle, metadata, driver, evidence_dir)
                    signal.alarm(0)
                    record.update(result)
                    record["status"] = "passed"
                except SmokeError as error:
                    signal.alarm(0)
                    record["failure_stage"] = error.stage
                    record["host"] = {"os": operating_system()}
                except (OSError, subprocess.SubprocessError, ValueError, TypeError):
                    signal.alarm(0)
                    record["failure_stage"] = "harness-runtime"
                    record["host"] = {"os": operating_system()}
                record_path = evidence_dir / "run.json"
                record_path.write_text(json.dumps(record, indent=2, sort_keys=True) + "\n", encoding="utf-8")
                os.chmod(record_path, 0o600)
                print(json.dumps({
                    "status": record["status"],
                    "evidence": record_path.relative_to(ROOT).as_posix(),
                    "failure_stage": record.get("failure_stage"),
                    "bundle_id": metadata["bundle_id"],
                    "bundle_version": metadata["bundle_version"],
                    "executable_sha256": metadata["executable_sha256"],
                    "gui_launched": record.get("app") is not None,
                }, sort_keys=True))
                return 0 if record["status"] == "passed" else 1
    except SmokeError as error:
        print(json.dumps({"status": "blocked", "stage": error.stage, "gui_launched": False}, sort_keys=True),
              file=sys.stderr)
        return 2
    except (OSError, subprocess.SubprocessError, ValueError):
        print(json.dumps({"status": "blocked", "stage": "harness-preflight", "gui_launched": False}, sort_keys=True),
              file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
