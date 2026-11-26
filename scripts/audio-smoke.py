#!/usr/bin/env python3
"""Run a synthetic, temporary-home speech UI smoke against an exact app bundle."""
from __future__ import annotations

import argparse
import errno
from email import policy
from email.parser import BytesParser
import fcntl
import hashlib
import io
import json
import math
import os
from pathlib import Path
import platform
import plistlib
import re
import select
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import wave


ROOT = Path(__file__).resolve().parent.parent
DRIVER_SOURCE = ROOT / "scripts/audio-smoke-driver.swift"
CHAT_FIXTURE = ROOT / "scripts/fixtures/gui-smoke-settings.json"
EVIDENCE_ROOT = ROOT / "docs/development/evidence/followup-20261122/gui"
EXPECTED_BUNDLE_ID = "fm.sergey.ForgetfulChat"
CHAT_MODEL_ID = "synthetic-audio-chat"
TTS_MODEL_ID = "synthetic-audio-tts"
STT_MODEL_ID = "synthetic-audio-stt"
CHAT_CANARY = "AUDIO_SMOKE_CANARY_83A1: return one paragraph, one code block, and one table."
TTS_BLOCK_TEXT = "Synthetic audio smoke marker paragraph."
ASSISTANT_RESPONSE = (
    TTS_BLOCK_TEXT
    + "\n\n```text\nAUDIO_SMOKE_CODE_BLOCK\n```\n\n"
    + "| Smoke | Result |\n|---|---|\n| Audio | ready |\n"
)
MOCK_MAX_CHAT_REQUEST = 10 * 1024 * 1024
MOCK_MAX_AUDIO_REQUEST = 16 * 1024 * 1024 + 16 * 1024
MOCK_TTS_DURATION_SECONDS = 8


class SmokeError(Exception):
    """A stage-only harness failure that carries no endpoint or content data."""

    def __init__(self, stage: str):
        super().__init__(stage)
        self.stage = stage


def handle_termination(_signum: int, _frame: object) -> None:
    """Turns a wrapper's graceful TERM request into a stage-only exception that runs owned cleanup."""
    raise SmokeError("interrupted")


class MockJournal:
    """Stores only request counts, byte sizes and synthetic-match booleans."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._entries: list[dict[str, object]] = []
        self._overflowed = False
        self.chat_seen = threading.Event()
        self.tts_seen = threading.Event()
        self.held_tts_seen = threading.Event()
        self.release_held_tts = threading.Event()
        self.held_tts_finished = threading.Event()
        self.stt_seen = threading.Event()
        self._tts_count = 0

    def record(self, entry: dict[str, object]) -> int:
        """Adds one metadata-only event and releases its bounded wait gate."""
        kind = entry.get("kind")
        with self._lock:
            if kind == "tts":
                self._tts_count += 1
            tts_count = self._tts_count
            stored_entry = dict(entry)
            if kind == "tts":
                stored_entry["held_response"] = tts_count >= 2
            if len(self._entries) < 64:
                self._entries.append(stored_entry)
            else:
                self._overflowed = True
        if kind == "chat":
            self.chat_seen.set()
        elif kind == "tts":
            self.tts_seen.set()
            if tts_count >= 2:
                self.held_tts_seen.set()
        elif kind == "stt":
            self.stt_seen.set()
        return tts_count

    @property
    def overflowed(self) -> bool:
        """Reports whether the fixed-size metadata journal discarded excess events."""
        with self._lock:
            return self._overflowed

    def snapshot(self) -> list[dict[str, object]]:
        """Returns a copy of the metadata journal for assertions and evidence."""
        with self._lock:
            return [dict(entry) for entry in self._entries]

    def write(self, path: Path) -> None:
        """Writes newline-delimited metadata records without request bodies or transcript text."""
        records = self.snapshot()
        path.write_text("".join(json.dumps(item, sort_keys=True) + "\n" for item in records), encoding="utf-8")


def synthetic_wave() -> bytes:
    """Builds an eight-second mono PCM WAV entirely in memory for playback-state checks."""
    sample_rate = 16000
    samples = bytearray()
    for index in range(sample_rate * MOCK_TTS_DURATION_SECONDS):
        amplitude = int(5000 * math.sin(2 * math.pi * 440 * index / sample_rate))
        samples.extend(struct.pack("<h", amplitude))
    output = io.BytesIO()
    with wave.open(output, "wb") as wav_file:
        wav_file.setnchannels(1)
        wav_file.setsampwidth(2)
        wav_file.setframerate(sample_rate)
        wav_file.writeframes(samples)
    return output.getvalue()


class AudioMockHandler(BaseHTTPRequestHandler):
    """Serves only synthetic chat/audio responses and never logs raw requests."""

    journal: MockJournal
    audio_bytes: bytes

    def do_GET(self) -> None:
        """Returns a synthetic model list for clients that explicitly request discovery."""
        if self.path != "/v1/models":
            self._reply(404, b"{}", "application/json")
            self.journal.record({"kind": "unexpected-get", "request_bytes": 0})
            return
        payload = json.dumps({"data": [{"id": CHAT_MODEL_ID}]}).encode("utf-8")
        self._reply(200, payload, "application/json")
        self.journal.record({"kind": "models", "request_bytes": 0, "response_bytes": len(payload)})

    def do_POST(self) -> None:
        """Dispatches one bounded synthetic chat, speech, or transcription request."""
        length = self._content_length()
        if length is None:
            self._reply(411, b"{}", "application/json")
            self.journal.record({"kind": "bad-length", "request_bytes": 0})
            return
        if length > MOCK_MAX_AUDIO_REQUEST:
            self._reply(413, b"{}", "application/json")
            self.journal.record({"kind": "oversized-request", "request_bytes": length})
            return
        body = self.rfile.read(length)
        if len(body) != length:
            self._reply(400, b"{}", "application/json")
            self.journal.record({"kind": "short-request", "request_bytes": len(body)})
            return
        if self.path == "/v1/chat/completions":
            self._chat(body)
        elif self.path == "/v1/audio/speech":
            self._speech(body)
        elif self.path == "/v1/audio/transcriptions":
            self._transcription(body)
        else:
            self._reply(404, b"{}", "application/json")
            self.journal.record({"kind": "unexpected-post", "request_bytes": len(body)})

    def _content_length(self) -> int | None:
        """Parses a positive bounded request length without reflecting its header value."""
        raw = self.headers.get("Content-Length")
        if raw is None or not raw.isascii() or not raw.isdecimal() or len(raw) > 10:
            return None
        return int(raw)

    def _chat(self, body: bytes) -> None:
        """Checks the synthetic prompt and emits a multi-block answer over SSE."""
        try:
            request = json.loads(body)
            messages = request.get("messages", [])
            prompt = next(item.get("content") for item in reversed(messages) if item.get("role") == "user")
            prompt_match = prompt == CHAT_CANARY
            model_match = request.get("model") == CHAT_MODEL_ID
            stream = request.get("stream") is True
        except (ValueError, TypeError, StopIteration, AttributeError):
            prompt_match = model_match = stream = False
        self.journal.record({
            "kind": "chat", "request_bytes": len(body), "prompt_match": prompt_match,
            "model_match": model_match, "stream": stream,
        })
        if not (prompt_match and model_match and stream):
            self._reply(400, b"{}", "application/json")
            return
        chunks = [
            {"choices": [{"index": 0, "delta": {"role": "assistant"}, "finish_reason": None}]},
            {"choices": [{"index": 0, "delta": {"content": TTS_BLOCK_TEXT + "\n\n"}, "finish_reason": None}]},
            {"choices": [{"index": 0, "delta": {"content": "```text\nAUDIO_SMOKE_CODE_BLOCK\n```\n\n"}, "finish_reason": None}]},
            {"choices": [{"index": 0, "delta": {"content": "| Smoke | Result |\n|---|---|\n| Audio | ready |\n"}, "finish_reason": None}]},
            {"choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]},
        ]
        stream_body = b"".join(
            b"data: " + json.dumps(chunk, separators=(",", ":")).encode("utf-8") + b"\n\n"
            for chunk in chunks
        ) + b"data: [DONE]\n\n"
        self._reply(200, stream_body, "text/event-stream; charset=utf-8")

    def _speech(self, body: bytes) -> None:
        """Checks the exact first sentence of whole-answer speech in memory and returns synthetic WAV despite requested MP3."""
        try:
            request = json.loads(body)
            exact_text = request.get("input") == TTS_BLOCK_TEXT
            model_match = request.get("model") == TTS_MODEL_ID
            voice_match = request.get("voice") == "F1"
            format_match = request.get("response_format") == "mp3"
        except (ValueError, TypeError, AttributeError):
            exact_text = model_match = voice_match = format_match = False
        tts_index = self.journal.record({
            "kind": "tts", "request_bytes": len(body),
            "input_bytes": len(str(TTS_BLOCK_TEXT).encode("utf-8")),
            "exact_first_sentence_match": exact_text, "model_match": model_match,
            "voice_match": voice_match, "requested_mp3": format_match,
            "response_bytes": len(self.audio_bytes), "actual_response_wav": True,
        })
        if not (exact_text and model_match and voice_match and format_match):
            self._reply(400, b"{}", "application/json")
            return
        if tts_index >= 2:
            self.journal.record({"kind": "held-tts-wait", "held_response": True})
            try:
                released = self.journal.release_held_tts.wait(20)
                delivered = self._reply(200, self.audio_bytes, "audio/wav") if released else False
                self.journal.record({
                    "kind": "held-tts-release", "released_after_stop": released,
                    "response_write_succeeded": delivered,
                })
            finally:
                self.journal.held_tts_finished.set()
            return
        self._reply(200, self.audio_bytes, "audio/wav")

    def _transcription(self, body: bytes) -> None:
        """Accepts a bounded multipart fixture and returns synthetic recognized text without logging either."""
        content_type = self.headers.get("Content-Type", "")
        wrapped = b"Content-Type: " + content_type.encode("ascii", errors="ignore") + b"\r\nMIME-Version: 1.0\r\n\r\n" + body
        fields: dict[str, bytes] = {}
        try:
            message = BytesParser(policy=policy.default).parsebytes(wrapped)
            for part in message.iter_parts():
                disposition = part.get_content_disposition()
                name = part.get_param("name", header="content-disposition")
                if disposition == "form-data" and isinstance(name, str):
                    fields[name] = part.get_payload(decode=True) or b""
            model_match = fields.get("model", b"").decode("utf-8") == STT_MODEL_ID
            file_present = bool(fields.get("file"))
            response_json = fields.get("response_format", b"").decode("ascii", errors="ignore") == "json"
            language_present = "language" in fields
        except (ValueError, TypeError, AttributeError):
            model_match = file_present = response_json = language_present = False
        self.journal.record({
            "kind": "stt", "request_bytes": len(body), "model_match": model_match,
            "file_present": file_present, "response_json": response_json,
            "language_present": language_present,
            "file_bytes": len(fields.get("file", b"")),
        })
        if not (model_match and file_present and response_json):
            self._reply(400, b"{}", "application/json")
            return
        self._reply(200, b'{"text":"Synthetic transcription result."}', "application/json")

    def _reply(self, status: int, body: bytes, content_type: str) -> bool:
        """Sends a fixed-length synthetic response and reports only whether the socket accepted it."""
        try:
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            if body:
                self.wfile.write(body)
                self.wfile.flush()
            return True
        except OSError:
            return False

    def log_message(self, _format: str, *_args: object) -> None:
        """Suppresses BaseHTTPRequestHandler's default raw-path/request logging."""
        return

    def handle_error(self, _request: socket.socket, _client_address: tuple[str, int]) -> None:
        """Suppresses tracebacks that might otherwise include request or host details."""
        return


def configure_handler(journal: MockJournal, audio_bytes: bytes) -> type[AudioMockHandler]:
    """Creates a handler type bound to one run's in-memory synthetic response and journal."""
    return type("BoundAudioMockHandler", (AudioMockHandler,), {"journal": journal, "audio_bytes": audio_bytes})


class BoundedThreadingHTTPServer(ThreadingHTTPServer):
    """Limits concurrent loopback handlers and idle request reads for each smoke run."""

    request_queue_size = 16
    daemon_threads = True

    def __init__(self, server_address: tuple[str, int], handler: type[AudioMockHandler]) -> None:
        self._request_slots = threading.BoundedSemaphore(16)
        super().__init__(server_address, handler)

    def get_request(self) -> tuple[socket.socket, tuple[str, int]]:
        """Sets a fixed socket deadline so incomplete synthetic requests cannot hang shutdown."""
        connection, address = super().get_request()
        connection.settimeout(15)
        return connection, address

    def process_request(self, request: socket.socket, client_address: tuple[str, int]) -> None:
        """Applies backpressure at a fixed maximum number of request worker threads."""
        self._request_slots.acquire()
        try:
            super().process_request(request, client_address)
        except BaseException:
            self._request_slots.release()
            raise

    def process_request_thread(self, request: socket.socket, client_address: tuple[str, int]) -> None:
        """Releases one worker slot after its bounded HTTP handler exits."""
        try:
            super().process_request_thread(request, client_address)
        finally:
            self._request_slots.release()


def settings_payload(port: int) -> bytes:
    """Creates a one-chat, two-audio-profile settings fixture with explicit matching defaults."""
    settings = json.loads(CHAT_FIXTURE.read_text(encoding="utf-8"))
    chat = settings["providers"][0]
    chat["id"] = "7C454EC0-5B88-4CF8-9BB5-17A6603CAAA1"
    chat["name"] = "Synthetic audio smoke chat"
    chat["baseURL"] = f"http://127.0.0.1:{port}/v1"
    chat["models"] = [{"id": CHAT_MODEL_ID, "name": "Synthetic audio chat", "chat": "supported", "vision": "unsupported", "imageGeneration": "unsupported", "isManual": True}]
    chat["selectedModelID"] = CHAT_MODEL_ID
    chat["imageActionMode"] = "disabled"
    settings["providers"] = [chat]
    settings["defaultChatProviderID"] = chat["id"]
    settings.pop("imageProvider", None)
    settings.pop("additionalImageProviders", None)
    settings.pop("defaultImageProviderID", None)
    common = {
        "baseURL": f"http://127.0.0.1:{port}/v1",
        "auth": {"mode": "none", "headerName": "Authorization", "secret": ""},
        "customHeaders": [], "firstByteTimeoutSeconds": 10, "idleTimeoutSeconds": 10,
        "totalTimeoutSeconds": 45,
    }
    tts = {
        "id": "B5274B40-E0C8-41A4-B6A4-E8A0480271E1", "name": "Synthetic TTS",
        "kind": "tts", "path": "audio/speech", "modelID": TTS_MODEL_ID,
        "voice": "F1", "speed": 1, "responseFormat": "mp3", "sentencesPerChunk": 1,
    }
    stt = {
        "id": "C8082D54-1952-4A6C-A617-DADAF70916B4", "name": "Synthetic STT",
        "kind": "stt", "path": "audio/transcriptions", "modelID": STT_MODEL_ID,
        "language": None, "speed": 1, "responseFormat": "json",
    }
    settings["audioProviders"] = [{**common, **tts}, {**common, **stt}]
    settings["defaultTTSProviderID"] = tts["id"]
    settings["defaultSTTProviderID"] = stt["id"]
    settings["behavior"]["quitConfirm"] = False
    return (json.dumps(settings, indent=2, sort_keys=True) + "\n").encode("utf-8")


def parse_bundle(raw: Path) -> tuple[Path, Path, dict[str, object]]:
    """Validates an absolute non-symlink app bundle and reads only its metadata and executable hash."""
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
    digest_state = hashlib.sha256()
    with executable.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest_state.update(block)
    digest = digest_state.hexdigest()
    metadata = {
        "bundle_name": bundle.name,
        "bundle_id": EXPECTED_BUNDLE_ID,
        "bundle_version": str(info.get("CFBundleVersion", "unknown")),
        "short_version": str(info.get("CFBundleShortVersionString", "unknown")),
        "executable_sha256": digest,
        "bundle_argument_was_absolute": True,
    }
    return bundle, executable, metadata


def require_console_account() -> dict[str, object]:
    """Requires the non-root process to own the active macOS console session."""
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
    """Refuses to automate an existing ForgetfulChatApp process owned by this account."""
    result = subprocess.run(
        ["pgrep", "-x", "-u", str(uid), "ForgetfulChatApp"],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False, timeout=5,
    )
    if result.returncode != 1:
        raise SmokeError("existing-app-process")


def compile_driver(work: Path) -> Path:
    """Compiles the native driver into an isolated temporary output and module-cache directory."""
    sdk_output = subprocess.check_output([sys.executable, str(ROOT / "scripts/select_sdk.py")], text=True, timeout=10)
    sdk_lines = [line.strip() for line in sdk_output.splitlines() if line.strip()]
    if not sdk_lines or not Path(sdk_lines[-1]).is_dir():
        raise SmokeError("sdk-selection")
    sdk = sdk_lines[-1]
    module_cache = work / "swift-modules"
    binary = work / "audio-smoke-driver"
    module_cache.mkdir(mode=0o700)
    result = subprocess.run(
        ["swiftc", "-parse-as-library", "-sdk", sdk, "-module-cache-path", str(module_cache), str(DRIVER_SOURCE), "-o", str(binary)],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False, timeout=60,
    )
    if result.returncode != 0:
        raise SmokeError("driver-compile")
    return binary


def driver_json(driver: Path, *arguments: str, env: dict[str, str] | None = None, input_text: str | None = None,
                timeout: float = 10) -> dict[str, object]:
    """Runs one bounded native-driver action and parses its metadata-only JSON response."""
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
        raise SmokeError("driver-" + (arguments[0] if arguments else "action") + "-" + stage)
    try:
        value = json.loads(result.stdout.strip().splitlines()[-1])
    except (ValueError, IndexError):
        raise SmokeError("driver-output") from None
    if not isinstance(value, dict):
        raise SmokeError("driver-output")
    return value


def read_launch_event(process: subprocess.Popen[str], expected: str, timeout: float) -> dict[str, object]:
    """Reads one LaunchServices JSON event without retaining helper diagnostics or local paths."""
    if process.stdout is None:
        raise SmokeError("launcher-output")
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        ready, _, _ = select.select([process.stdout], [], [], min(0.2, max(0, deadline - time.monotonic())))
        if not ready:
            if process.poll() is not None:
                raise SmokeError("launcher-exited-early")
            continue
        line = process.stdout.readline()
        if not line:
            continue
        try:
            event = json.loads(line)
        except ValueError:
            continue
        if isinstance(event, dict) and event.get("event") == expected:
            return event
    raise SmokeError("launcher-timeout")


def read_remaining_events(output: str) -> list[dict[str, object]]:
    """Extracts structured launcher events while discarding any non-JSON framework output."""
    events: list[dict[str, object]] = []
    for line in output.splitlines():
        try:
            value = json.loads(line)
        except ValueError:
            continue
        if isinstance(value, dict) and value.get("event") in {"TERMINATED", "FAIL"}:
            events.append(value)
    return events


def process_is_alive(pid: int) -> bool:
    """Checks only the PID launched by this harness and rejects zombies."""
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    result = subprocess.run(["ps", "-p", str(pid), "-o", "stat="], text=True, capture_output=True, timeout=3)
    state = result.stdout.strip()
    return bool(state) and not state.startswith("Z")


def temporary_file_snapshot(root: Path) -> dict[str, tuple[int, int]]:
    """Returns file sizes and permission bits under the synthetic home without storing names in evidence."""
    snapshot: dict[str, tuple[int, int]] = {}
    for directory, dirnames, filenames in os.walk(root, followlinks=False):
        dirnames[:] = [name for name in dirnames if not (Path(directory) / name).is_symlink()]
        for name in filenames:
            path = Path(directory) / name
            try:
                info = path.lstat()
            except OSError:
                continue
            if path.is_symlink() or not path.is_file():
                continue
            snapshot[str(path.relative_to(root))] = (info.st_size, info.st_mode & 0o777)
    return snapshot


def count_canary_hits(root: Path) -> tuple[int, bool]:
    """Returns a canary hit count and completeness flag from a bounded streaming scan."""
    canaries = [CHAT_CANARY.encode("utf-8"), TTS_BLOCK_TEXT.encode("utf-8"), b"AUDIO_SMOKE_CODE_BLOCK"]
    hits = 0
    scanned_bytes = 0
    scan_limit = 256 * 1024 * 1024
    overlap_limit = max(len(value) for value in canaries) - 1
    for directory, dirnames, filenames in os.walk(root, followlinks=False):
        dirnames[:] = [name for name in dirnames if not (Path(directory) / name).is_symlink()]
        for name in filenames:
            path = Path(directory) / name
            try:
                info = path.lstat()
                if path.is_symlink() or not path.is_file():
                    continue
                if info.st_size > scan_limit - scanned_bytes:
                    return hits, False
                scanned_bytes += info.st_size
                with path.open("rb") as stream:
                    previous = b""
                    while True:
                        chunk = stream.read(1024 * 1024)
                        if not chunk:
                            break
                        combined = previous + chunk
                        for canary in canaries:
                            offset = 0
                            while True:
                                index = combined.find(canary, offset)
                                if index < 0:
                                    break
                                if index + len(canary) > len(previous):
                                    hits += 1
                                offset = index + 1
                        previous = combined[-overlap_limit:] if overlap_limit else b""
            except OSError:
                return hits, False
    return hits, True


def write_settings(home: Path, port: int) -> tuple[Path, bytes]:
    """Creates a private synthetic config with one explicit chat, TTS and STT default."""
    support = home / "Library/Application Support/ForgetfulChat"
    support.mkdir(mode=0o700, parents=True)
    config_path = support / "config.json"
    payload = settings_payload(port)
    descriptor = os.open(config_path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(descriptor, "wb") as stream:
        stream.write(payload)
        stream.flush()
        os.fsync(stream.fileno())
    return config_path, payload


def start_mock(journal: MockJournal, audio_bytes: bytes) -> tuple[ThreadingHTTPServer, threading.Thread, int]:
    """Starts the only test HTTP service on an ephemeral IPv4 loopback port."""
    server = BoundedThreadingHTTPServer(("127.0.0.1", 0), configure_handler(journal, audio_bytes))
    thread = threading.Thread(target=server.serve_forever, name="audio-smoke-mock", daemon=True)
    thread.start()
    return server, thread, int(server.server_address[1])


def post_synthetic(url: str, body: bytes, content_type: str) -> tuple[int, str, bytes]:
    """Posts one bounded in-memory fixture to the ephemeral loopback mock and reads its response."""
    request = urllib.request.Request(url, data=body, headers={"Content-Type": content_type}, method="POST")
    with urllib.request.urlopen(request, timeout=5) as response:
        return response.status, response.headers.get("Content-Type", ""), response.read(MOCK_MAX_AUDIO_REQUEST)


def validate_mock_routes() -> dict[str, object]:
    """Self-checks all synthetic routes and the held-response gate without opening the app or using a microphone."""
    journal = MockJournal()
    wave_bytes = synthetic_wave()
    server, thread, port = start_mock(journal, wave_bytes)
    base = f"http://127.0.0.1:{port}/v1"
    held_result: dict[str, object] = {}
    held_thread: threading.Thread | None = None
    try:
        settings = json.loads(settings_payload(port))
        tts = next(item for item in settings["audioProviders"] if item["kind"] == "tts")
        stt = next(item for item in settings["audioProviders"] if item["kind"] == "stt")
        if settings.get("defaultChatProviderID") != settings["providers"][0].get("id") or \
                settings.get("defaultTTSProviderID") != tts.get("id") or \
                settings.get("defaultSTTProviderID") != stt.get("id") or \
                settings["providers"][0].get("imageActionMode") != "disabled":
            raise SmokeError("synthetic-settings-self-check")

        chat_request = json.dumps({
            "model": CHAT_MODEL_ID,
            "stream": True,
            "messages": [{"role": "user", "content": CHAT_CANARY}],
        }, separators=(",", ":")).encode("utf-8")
        status, content_type, chat_response = post_synthetic(
            base + "/chat/completions", chat_request, "application/json",
        )
        if status != 200 or not content_type.startswith("text/event-stream") or \
                b"AUDIO_SMOKE_CODE_BLOCK" not in chat_response or b"| Smoke | Result |" not in chat_response or \
                b"data: [DONE]" not in chat_response:
            raise SmokeError("chat-mock-self-check")

        speech_request = json.dumps({
            "model": TTS_MODEL_ID, "input": TTS_BLOCK_TEXT, "voice": "F1",
            "speed": 1, "response_format": "mp3",
        }, separators=(",", ":")).encode("utf-8")
        speech_status, speech_type, speech_response = post_synthetic(
            base + "/audio/speech", speech_request, "application/json",
        )
        if speech_status != 200 or speech_type != "audio/wav" or speech_response != wave_bytes:
            raise SmokeError("tts-mock-self-check")

        def request_held_response() -> None:
            try:
                code, media_type, content = post_synthetic(
                    base + "/audio/speech", speech_request, "application/json",
                )
                held_result.update({"status": code, "content_type": media_type, "matches_wave": content == wave_bytes})
            except Exception:
                held_result["request_failed"] = True

        held_thread = threading.Thread(target=request_held_response, name="audio-smoke-held-self-check", daemon=True)
        held_thread.start()
        if not journal.held_tts_seen.wait(5):
            raise SmokeError("held-tts-self-check-start")
        journal.release_held_tts.set()
        if not journal.held_tts_finished.wait(5):
            raise SmokeError("held-tts-self-check-release")
        held_thread.join(timeout=5)
        if held_thread.is_alive() or held_result.get("status") != 200 or \
                held_result.get("content_type") != "audio/wav" or not held_result.get("matches_wave"):
            raise SmokeError("held-tts-self-check-response")

        boundary = "AUDIO-SMOKE-SELF-CHECK-BOUNDARY"
        multipart = (
            f"--{boundary}\r\nContent-Disposition: form-data; name=\"model\"\r\n\r\n{STT_MODEL_ID}\r\n"
            f"--{boundary}\r\nContent-Disposition: form-data; name=\"response_format\"\r\n\r\njson\r\n"
            f"--{boundary}\r\nContent-Disposition: form-data; name=\"language\"\r\n\r\nen\r\n"
            f"--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\n"
            "Content-Type: audio/wav\r\n\r\n"
        ).encode("utf-8") + wave_bytes + f"\r\n--{boundary}--\r\n".encode("utf-8")
        stt_status, stt_type, stt_response = post_synthetic(
            base + "/audio/transcriptions", multipart, f"multipart/form-data; boundary={boundary}",
        )
        try:
            transcript = json.loads(stt_response).get("text")
        except (json.JSONDecodeError, AttributeError):
            transcript = None
        if stt_status != 200 or not stt_type.startswith("application/json") or \
                transcript != "Synthetic transcription result.":
            raise SmokeError("stt-mock-self-check")
        events = journal.snapshot()
        if journal.overflowed or len([item for item in events if item.get("kind") == "chat"]) != 1 or \
                len([item for item in events if item.get("kind") == "tts"]) != 2 or \
                len([item for item in events if item.get("kind") == "stt"]) != 1:
            raise SmokeError("mock-journal-self-check")
    except (OSError, urllib.error.URLError, ValueError, StopIteration):
        raise SmokeError("mock-self-check") from None
    finally:
        journal.release_held_tts.set()
        if held_thread is not None:
            held_thread.join(timeout=2)
        server.shutdown()
        server.server_close()
        thread.join(timeout=2)
    if not port_is_closed(port):
        raise SmokeError("mock-self-check-cleanup")
    return {
        "chat_route": True,
        "speech_route": True,
        "held_speech_release": True,
        "transcription_route": True,
        "transcription_fixture_in_memory": True,
        "loopback_port_closed": True,
    }


def port_is_closed(port: int) -> bool:
    """Checks that the synthetic server's loopback port refuses connections after shutdown."""
    probe = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    probe.settimeout(1)
    try:
        return probe.connect_ex(("127.0.0.1", port)) == errno.ECONNREFUSED
    finally:
        probe.close()


def operating_system() -> dict[str, str]:
    """Reads current macOS product, version and build identifiers without user configuration."""
    def read(*args: str) -> str:
        result = subprocess.run(["sw_vers", *args], capture_output=True, text=True, timeout=5, check=False)
        return result.stdout.strip() if result.returncode == 0 else "unavailable"
    return {
        "product": read("-productName"),
        "version": read("-productVersion"),
        "build": read("-buildVersion"),
        "architecture": platform.machine(),
    }


def run_preflight(driver: Path, bundle_metadata: dict[str, object]) -> dict[str, object]:
    """Checks active-console and native automation permissions without launching or prompting the app."""
    account = require_console_account()
    permissions = driver_json(driver, "preflight")
    result = {"event": "PREFLIGHT", **bundle_metadata, "account": account, "permissions": permissions}
    if not permissions.get("accessibility") or not permissions.get("keyboard_event_posting"):
        raise SmokeError("gui-permissions")
    return result


def read_only_preflight(driver: Path) -> dict[str, object]:
    """Returns sanitized console and native permission booleans without requiring an app bundle."""
    account = require_console_account()
    permissions = driver_json(driver, "preflight")
    return {
        "event": "PREFLIGHT_ONLY",
        "host": {"os": operating_system()},
        "console_account": account,
        "permissions": permissions,
        "automation_ready": bool(permissions.get("accessibility") and permissions.get("keyboard_event_posting")),
    }


def metadata_delta(before: dict[str, tuple[int, int]], after: dict[str, tuple[int, int]],
                   config_path: Path, home: Path, expected_config: bytes) -> dict[str, object]:
    """Summarizes temporary-home file deltas and confirms the synthetic settings bytes stayed unchanged."""
    new_paths = set(after) - set(before)
    old_paths = set(before) - set(after)
    new_bytes = sum(after[name][0] for name in new_paths)
    try:
        settings_unchanged = config_path.read_bytes() == expected_config
        settings_mode = config_path.stat().st_mode & 0o777
    except OSError:
        settings_unchanged = False
        settings_mode = 0
    canary_hits, canary_scan_complete = count_canary_hits(home)
    return {
        "before_file_count": len(before),
        "after_file_count": len(after),
        "new_file_count": len(new_paths),
        "removed_file_count": len(old_paths),
        "new_file_bytes": new_bytes,
        "settings_file_mode": f"{settings_mode:04o}",
        "synthetic_settings_unchanged": settings_unchanged,
        "synthetic_home_canary_hits": canary_hits,
        "synthetic_home_canary_scan_complete": canary_scan_complete,
    }


def execute_run(bundle: Path, executable: Path, metadata: dict[str, object], driver: Path,
                evidence_dir: Path) -> dict[str, object]:
    """Runs one bounded synthetic chat and answer-level Speak/Stop flow through the supplied bundle."""
    account = require_console_account()
    require_no_existing_app(os.getuid())
    journal = MockJournal()
    mock_server, mock_thread, port = start_mock(journal, synthetic_wave())
    app_pid: int | None = None
    launcher: subprocess.Popen[str] | None = None
    launcher_output: str = ""
    launcher_event: dict[str, object] | None = None
    forced_termination = False
    home_context = tempfile.TemporaryDirectory(prefix="forgetfulchat-audio-home-")
    home = Path(home_context.name)
    settings_path: Path | None = None
    settings_bytes: bytes | None = None
    before: dict[str, tuple[int, int]] = {}
    actions: dict[str, object] = {
        "settings_fixture_seeded": True,
        "dictate_control_observed": False,
        "voice_mode_control_observed": False,
        "dictate_started": False,
        "voice_mode_started": False,
        "physical_microphone_used": False,
        "clipboard_touched": False,
        "settings_editor_opened": False,
        "held_tts_request_stopped_while_generating": False,
        "held_response_released_after_stop": False,
        "no_late_playback_after_held_response_release": False,
    }
    app_record: dict[str, object] = {}
    privacy_record: dict[str, object] = {}
    try:
        os.chmod(home, 0o700)
        settings_path, settings_bytes = write_settings(home, port)
        app_environment = dict(os.environ)
        app_environment["HOME"] = str(home)
        app_environment["CFFIXED_USER_HOME"] = str(home)
        config_support_probe = subprocess.run(
            [str(driver), "support-path"], env=app_environment, text=True, capture_output=True,
            check=False, timeout=5,
        )
        expected_support = str(home / "Library/Application Support")
        if config_support_probe.returncode != 0 or config_support_probe.stdout.strip() != expected_support:
            raise SmokeError("temporary-support-path")
        before = temporary_file_snapshot(home)
        launcher = subprocess.Popen(
            [str(driver), "launch", str(bundle), str(home)],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, bufsize=1,
        )
        launch = read_launch_event(launcher, "LAUNCH", 30)
        app_pid = int(launch.get("pid", 0))
        if app_pid <= 0 or not launch.get("bundle_path_matches") or launch.get("bundle_id") != EXPECTED_BUNDLE_ID:
            raise SmokeError("launchservices-bundle-match")
        launch_started = time.monotonic()
        send_result = driver_json(driver, "send", str(app_pid), input_text=CHAT_CANARY, timeout=20)
        if send_result.get("event") != "SEND" or not send_result.get("composer_set") or not send_result.get("button_pressed"):
            raise SmokeError("chat-submit")
        actions["synthetic_chat_submitted"] = True
        if not journal.chat_seen.wait(20):
            raise SmokeError("chat-mock-timeout")
        play_result = driver_json(driver, "play", str(app_pid), timeout=75)
        if play_result.get("event") != "AUDIO_UI":
            raise SmokeError("audio-ui-result")
        if play_result.get("speaker_answer_count", 0) != 1:
            raise SmokeError("incorrect-answer-speaker-count")
        actions["speaker_answer_count"] = play_result["speaker_answer_count"]
        if play_result.get("message_delete_count", 0) != 2 or play_result.get("thoughts_toggle_checked") is not True:
            raise SmokeError("delete-and-thought-controls")
        actions["request_answer_delete_controls_checked"] = True
        actions["message_delete_count"] = play_result["message_delete_count"]
        actions["thoughts_toggle_default_and_roundtrip_checked"] = True
        for field in (
            "dictate_control_observed", "voice_mode_control_observed", "tts_picker_observed",
            "stt_picker_observed", "speaker_pressed", "stop_pressed", "playback_stopped", "no_late_playback",
        ):
            actions[field] = bool(play_result.get(field))
        if not all(actions[field] for field in (
            "dictate_control_observed", "voice_mode_control_observed",
            "tts_picker_observed", "stt_picker_observed",
        )):
            raise SmokeError("audio-controls-not-observed")
        held_result = driver_json(driver, "held", str(app_pid), timeout=30)
        if held_result.get("event") != "HELD_TTS_STOPPED" or not all(held_result.get(key) for key in (
            "speaker_pressed", "generating_speech_observed", "whole_answer_context_speech_requested", "stop_pressed", "status_idle_before_release",
        )):
            raise SmokeError("held-tts-stop")
        actions["held_tts_request_stopped_while_generating"] = True
        if not journal.held_tts_seen.wait(10):
            raise SmokeError("held-tts-mock-timeout")
        journal.release_held_tts.set()
        if not journal.held_tts_finished.wait(10):
            raise SmokeError("held-tts-release-timeout")
        watch_result = driver_json(driver, "watch", str(app_pid), timeout=12)
        if watch_result.get("event") != "HELD_TTS_WATCH" or watch_result.get("no_late_playback") is not True:
            raise SmokeError("held-tts-late-playback")
        actions["held_response_released_after_stop"] = True
        actions["no_late_playback_after_held_response_release"] = True
        selection_result = driver_json(driver, "selection", str(app_pid), timeout=20)
        if selection_result.get("event") != "SELECTION_UI" or not all(selection_result.get(key) for key in (
            "whole_answer_menu_complete", "selected_text_menu_complete", "outside_click_deselected",
        )):
            raise SmokeError("selection-menu-flow")
        actions["selection_menu_and_outside_click_checked"] = True
        settings_result = driver_json(driver, "settings", str(app_pid), timeout=25)
        if settings_result.get("event") != "AUDIO_SETTINGS_UI" or not all(settings_result.get(key) for key in (
            "settings_provider_list_observed", "tts_draft_added", "fresh_id_copy_observed",
            "cancel_pressed", "settings_closed",
        )) or settings_result.get("settings_saved") is not False:
            raise SmokeError("audio-settings-draft-flow")
        actions["settings_editor_opened"] = True
        actions["audio_draft_added"] = True
        actions["audio_draft_copied_with_fresh_id"] = True
        actions["audio_draft_cancelled_without_save"] = True
        if not journal.tts_seen.wait(10):
            raise SmokeError("tts-mock-timeout")
        if not process_is_alive(app_pid):
            raise SmokeError("app-exited-before-liveness-check")
        observed_alive = time.monotonic() - launch_started
        if observed_alive < 5:
            time.sleep(5 - observed_alive)
            observed_alive = time.monotonic() - launch_started
        app_record = {
            "pid": app_pid,
            "bundle_name": metadata["bundle_name"],
            "bundle_id": launch.get("bundle_id"),
            "bundle_version": metadata["bundle_version"],
            "short_version": metadata["short_version"],
            "executable_sha256": metadata["executable_sha256"],
            "launchservices_bundle_path_match": launch.get("bundle_path_matches"),
            "minimum_liveness_seconds": 5,
            "observed_liveness_seconds": round(observed_alive, 2),
            "alive_before_quit": process_is_alive(app_pid),
        }
        if not app_record["alive_before_quit"] or observed_alive < 5:
            raise SmokeError("minimum-liveness")
        quit_result = driver_json(driver, "quit", str(app_pid), timeout=10)
        if quit_result.get("event") != "QUIT_ACTION" or not quit_result.get("quit_menu_pressed"):
            raise SmokeError("normal-quit-menu")
        if launcher is None:
            raise SmokeError("launcher-missing")
        try:
            remaining, _ = launcher.communicate(timeout=30)
        except subprocess.TimeoutExpired:
            raise SmokeError("normal-quit-timeout") from None
        launcher_output = remaining
        terminal_events = read_remaining_events(launcher_output)
        launcher_event = next((item for item in terminal_events if item.get("event") == "TERMINATED"), None)
        if launcher.returncode != 0 or launcher_event is None or int(launcher_event.get("pid", -1)) != app_pid:
            raise SmokeError("normal-quit-observation")
        app_record["normal_quit"] = True
        app_record["launcher_termination_seconds"] = round(float(launcher_event.get("elapsed_seconds", 0)), 2)
    finally:
        journal.release_held_tts.set()
        if journal.held_tts_seen.is_set():
            journal.held_tts_finished.wait(5)
        # The LaunchServices helper may exit before the app. Always clean the exact
        # captured fixture PID, independently of the helper's current process state.
        if app_pid is not None and process_is_alive(app_pid):
            try:
                subprocess.run([str(driver), "quit", str(app_pid)], stdout=subprocess.DEVNULL,
                               stderr=subprocess.DEVNULL, timeout=8, check=False)
                time.sleep(1)
            except (OSError, subprocess.TimeoutExpired):
                pass
            if process_is_alive(app_pid):
                forced_termination = True
                try:
                    os.kill(app_pid, signal.SIGTERM)
                    for _ in range(20):
                        if not process_is_alive(app_pid): break
                        time.sleep(0.1)
                    if process_is_alive(app_pid): os.kill(app_pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
        if launcher is not None and launcher.poll() is None:
            try:
                launcher.wait(timeout=5)
            except subprocess.TimeoutExpired:
                launcher.terminate()
                launcher.wait(timeout=5)
        if launcher is not None and launcher.stdout is not None:
            launcher.stdout.close()
        mock_server.shutdown()
        mock_server.server_close()
        mock_thread.join(timeout=2)
        after = temporary_file_snapshot(home)
        if settings_path is not None and settings_bytes is not None:
            privacy_record = metadata_delta(before, after, settings_path, home, settings_bytes)
        else:
            canary_hits, canary_scan_complete = count_canary_hits(home)
            privacy_record = {
                "before_file_count": len(before), "after_file_count": len(after),
                "synthetic_settings_unchanged": False,
                "synthetic_home_canary_hits": canary_hits,
                "synthetic_home_canary_scan_complete": canary_scan_complete,
            }
        journal.write(evidence_dir / "mock-journal.jsonl")
        home_context.cleanup()
        privacy_record["temporary_home_removed"] = not home.exists()
        privacy_record["mock_port_closed"] = port_is_closed(port)
        privacy_record["forced_termination_during_cleanup"] = forced_termination
        privacy_record["transcription_route_configured"] = True
        privacy_record["transcription_request_observed"] = journal.stt_seen.is_set()
        privacy_record["audio_files_staged"] = any(".wav" in name.lower() or "audio" in name.lower() for name in after)
    events = journal.snapshot()
    chat_events = [item for item in events if item.get("kind") == "chat"]
    tts_events = [item for item in events if item.get("kind") == "tts"]
    stt_events = [item for item in events if item.get("kind") == "stt"]
    unexpected_events = [item for item in events if str(item.get("kind", "")).startswith("unexpected")]
    held_release_events = [item for item in events if item.get("kind") == "held-tts-release"]
    if journal.overflowed or len(chat_events) != 1 or len(tts_events) != 2 or len(held_release_events) != 1 or stt_events or unexpected_events:
        raise SmokeError("mock-request-counts")
    if not all(chat_events[0].get(key) for key in ("prompt_match", "model_match", "stream")):
        raise SmokeError("mock-chat-payload")
    if not all(all(event.get(key) for key in (
        "exact_first_sentence_match", "model_match", "voice_match", "requested_mp3", "actual_response_wav",
    )) for event in tts_events) or tts_events[0].get("held_response") or not tts_events[1].get("held_response"):
        raise SmokeError("mock-tts-payload")
    if not held_release_events[0].get("released_after_stop"):
        raise SmokeError("held-tts-not-released")
    if not privacy_record.get("synthetic_settings_unchanged") or privacy_record.get("synthetic_home_canary_hits") != 0 or not privacy_record.get("synthetic_home_canary_scan_complete"):
        raise SmokeError("temporary-home-privacy")
    if privacy_record.get("audio_files_staged") or forced_termination:
        raise SmokeError("audio-lifecycle-cleanup")
    return {
        "status": "passed",
        "host": {"os": operating_system(), "console_account": account},
        "permissions": run_preflight(driver, metadata),
        "app": app_record,
        "actions": actions,
        "mock": {"chat_requests": 1, "tts_requests": 2, "stt_requests": 0,
                 "chat_prompt_match": True, "exact_spoken_first_sentence_match": True,
                 "requested_mp3_actual_wav": True, "held_response_released_after_stop": True,
                 "held_response_write_succeeded": held_release_events[0].get("response_write_succeeded"),
                 "journal_records": len(events)},
        "privacy": privacy_record,
        "trace": {"status": "not-run", "reason": "process-filtered tracing is run by scripts/audio-trace.py"},
    }


def main() -> int:
    """Validates a bundle, runs permission preflight, and optionally records one isolated GUI pass."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bundle", type=Path, help="Absolute path to the exact ForgetfulChat.app bundle.")
    parser.add_argument("--validate-harness", action="store_true", help="Compile the native driver in a temporary directory without launching an app.")
    parser.add_argument("--preflight-only", action="store_true", help="Check active-console and AX/post-event access without launching the app.")
    args = parser.parse_args()
    if args.validate_harness and args.preflight_only:
        parser.error("--validate-harness cannot be combined with --preflight-only")
    if args.bundle is None and not (args.validate_harness or args.preflight_only):
        parser.error("--bundle is required unless --validate-harness or --preflight-only is set")
    signal.signal(signal.SIGTERM, handle_termination)
    os.umask(0o077)
    try:
        if args.validate_harness:
            with tempfile.TemporaryDirectory(prefix="forgetfulchat-audio-driver-check-") as temporary:
                work = Path(temporary)
                os.chmod(work, 0o700)
                compile_driver(work)
            mock_result = validate_mock_routes()
            print(json.dumps({
                "status": "passed", "driver_compiled": True, "mock": mock_result,
                "gui_launched": False, "microphone_used": False,
            }, sort_keys=True))
            return 0
        bundle_metadata: dict[str, object] = {}
        bundle: Path | None = None
        executable: Path | None = None
        if args.bundle is not None:
            bundle, executable, bundle_metadata = parse_bundle(args.bundle)
        with tempfile.TemporaryDirectory(prefix="forgetfulchat-audio-driver-") as temporary:
            work = Path(temporary)
            os.chmod(work, 0o700)
            driver = compile_driver(work)
            if args.preflight_only:
                if bundle is None:
                    print(json.dumps(read_only_preflight(driver), sort_keys=True))
                    return 0
                result = run_preflight(driver, bundle_metadata)
                result["event"] = "PREFLIGHT_ONLY"
                result["os"] = operating_system()
                print(json.dumps(result, sort_keys=True))
                return 0
            if bundle is None or executable is None:
                raise SmokeError("bundle-path")

            EVIDENCE_ROOT.mkdir(mode=0o700, parents=True, exist_ok=True)
            stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
            evidence_dir = EVIDENCE_ROOT / f"run-{stamp}-{os.getpid()}"
            evidence_dir.mkdir(mode=0o700)
            lock_path = Path(tempfile.gettempdir()) / "forgetfulchat-audio-smoke.lock"
            with lock_path.open("a") as lock_file:
                try:
                    fcntl.flock(lock_file.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
                except BlockingIOError:
                    raise SmokeError("concurrent-audio-smoke") from None
                run_metadata: dict[str, object] = {
                    "started_utc": datetime.now(timezone.utc).isoformat(),
                    "bundle": bundle_metadata,
                    "status": "failed",
                }
                try:
                    preflight = run_preflight(driver, bundle_metadata)
                    run_metadata["preflight"] = preflight
                    result = execute_run(bundle, executable, bundle_metadata, driver, evidence_dir)
                    run_metadata.update(result)
                    run_metadata["status"] = "passed"
                except SmokeError as error:
                    run_metadata["failure_stage"] = error.stage
                    run_metadata["host"] = {"os": operating_system()}
                    run_metadata["trace"] = {
                        "status": "not-run",
                        "reason": "process-filtered tracing is run by scripts/audio-trace.py",
                    }
                except (OSError, subprocess.SubprocessError, ValueError):
                    run_metadata["failure_stage"] = "harness-runtime"
                    run_metadata["host"] = {"os": operating_system()}
                record_path = evidence_dir / "run.json"
                record_path.write_text(json.dumps(run_metadata, indent=2, sort_keys=True) + "\n", encoding="utf-8")
                os.chmod(record_path, 0o600)
                print(json.dumps({
                    "status": run_metadata["status"],
                    "evidence": str(record_path.relative_to(ROOT)),
                    "failure_stage": run_metadata.get("failure_stage"),
                    "bundle_id": bundle_metadata["bundle_id"],
                    "bundle_version": bundle_metadata["bundle_version"],
                    "executable_sha256": bundle_metadata["executable_sha256"],
                }, sort_keys=True))
                return 0 if run_metadata["status"] == "passed" else 1
    except SmokeError as error:
        print(json.dumps({"status": "blocked", "stage": error.stage}, sort_keys=True), file=sys.stderr)
        return 2
    except (OSError, subprocess.SubprocessError, ValueError):
        print(json.dumps({"status": "blocked", "stage": "harness-preflight"}, sort_keys=True), file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
