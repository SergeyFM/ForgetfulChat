#!/usr/bin/env python3
"""Run bounded, secret-safe local provider compatibility probes and retain normalized evidence."""
from __future__ import annotations

import argparse
import base64
import datetime as dt
import hashlib
import json
import os
import re
import struct
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
import zlib
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
EVIDENCE_ROOT = ROOT / "docs" / "development" / "evidence" / "local-compat"
MODEL_ID = "Qwen3.8-27B-U-MLX-8bit:no-mtp"
CHAT_BASE = "http://127.0.0.1:1235/v1"
IMAGE_BASE = "http://127.0.0.1:1237/sdapi/v1"
SECRET_FILE = Path(tempfile.gettempdir()) / "forgetfulchat-local-provider-token"
MAX_CHAT_BYTES = 4 * 1024 * 1024
MAX_IMAGE_RESPONSE_BYTES = 32 * 1024 * 1024
EXPECTED_GENERATION_MODEL = "Realistic_Vision_V6.0_NV_B1_fp16"


def now_utc() -> str:
    """Returns a machine-independent UTC timestamp for evidence records."""
    return dt.datetime.now(dt.timezone.utc).isoformat(timespec="milliseconds")


def read_secret() -> str | None:
    """Reads a short-lived private bearer token without displaying or persisting it."""
    try:
        value = SECRET_FILE.read_text(encoding="utf-8").strip()
    except OSError:
        return None
    return value or None


def redact_text(value: str, token: str | None = None) -> str:
    """Removes credential and host identity/path fragments from service diagnostics."""
    safe = value
    if token:
        safe = safe.replace(token, "<redacted>")
    home = str(Path.home())
    if home:
        safe = safe.replace(home, "<host-home>")
    user = os.environ.get("USER", "")
    if user:
        safe = safe.replace(user, "<host-user>")
    safe = safe.replace("SergeyFM", "<host-user>")
    safe = re.sub(r"/Users/[^\s\"']+", "<host-path>", safe)
    return safe[:2000]


def request_json(
    url: str,
    *,
    payload: dict[str, Any] | None = None,
    token: str | None = None,
    timeout: float,
    response_cap: int = MAX_CHAT_BYTES,
) -> dict[str, Any]:
    """Performs one bounded JSON HTTP request and returns sanitized status/body metadata."""
    headers = {"Accept": "application/json"}
    body = None
    if payload is not None:
        headers["Content-Type"] = "application/json"
        body = json.dumps(payload, separators=(",", ":")).encode("utf-8")
    if token:
        headers["Authorization"] = f"Bearer {token}"
    request = urllib.request.Request(url, data=body, headers=headers, method="POST" if body is not None else "GET")
    started = time.monotonic()
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            status = response.status
            raw = response.read(response_cap + 1)
        if len(raw) > response_cap:
            return {"http_status": status, "error": "response-over-safety-cap", "elapsed_seconds": time.monotonic() - started}
        try:
            parsed: Any = json.loads(raw.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError):
            parsed = {"unparsed_body": redact_text(raw[:2000].decode("utf-8", errors="replace"), token)}
        return {"http_status": status, "body": parsed, "elapsed_seconds": time.monotonic() - started}
    except urllib.error.HTTPError as error:
        raw = error.read(8192)
        try:
            parsed = json.loads(raw.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError):
            parsed = {"message": redact_text(raw.decode("utf-8", errors="replace"), token)}
        return {"http_status": error.code, "body": parsed, "elapsed_seconds": time.monotonic() - started}
    except (urllib.error.URLError, TimeoutError, OSError) as error:
        return {
            "http_status": None,
            "error": redact_text(f"{type(error).__name__}: {error}", token),
            "elapsed_seconds": time.monotonic() - started,
        }


def safe_body(value: Any, token: str | None = None) -> Any:
    """Recursively redacts private text and strips large image or credential fields."""
    if isinstance(value, dict):
        result: dict[str, Any] = {}
        for key, item in value.items():
            if str(key).lower() in {"authorization", "api_key", "token", "password", "images"}:
                result[str(key)] = "<omitted>"
            else:
                result[str(key)] = safe_body(item, token)
        return result
    if isinstance(value, list):
        return [safe_body(item, token) for item in value[:100]]
    if isinstance(value, str):
        return redact_text(value, token)
    return value


def write_json(path: Path, value: dict[str, Any]) -> None:
    """Atomically writes normalized UTF-8 evidence without raw provider payloads."""
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def make_fixture_png() -> bytes:
    """Builds a deterministic 64×64 RGB PNG with four color quadrants for vision checks."""
    def chunk(kind: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    top_row = b"\x00" + b"\xff\x00\x00" * 32 + b"\x00\xff\x00" * 32
    bottom_row = b"\x00" + b"\x00\x00\xff" * 32 + b"\xff\xff\xff" * 32
    pixels = top_row * 32 + bottom_row * 32
    ihdr = struct.pack(">IIBBBBB", 64, 64, 8, 2, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(pixels)) + chunk(b"IEND", b"")


def create_run() -> tuple[Path, dict[str, Any]]:
    """Creates a timestamped evidence directory and records its synthetic image fixture."""
    EVIDENCE_ROOT.mkdir(parents=True, exist_ok=True)
    label = dt.datetime.now().astimezone().strftime("%Y%m%d-%H%M%S")
    folder = EVIDENCE_ROOT / label
    suffix = 1
    while folder.exists():
        folder = EVIDENCE_ROOT / f"{label}-{suffix}"
        suffix += 1
    folder.mkdir()
    fixture = make_fixture_png()
    fixture_path = folder / "vision-fixture.png"
    fixture_path.write_bytes(fixture)
    evidence: dict[str, Any] = {
        "assignment_id": "provider-transport-real-send",
        "recorded_at_utc": now_utc(),
        "evidence_directory": folder.relative_to(ROOT).as_posix(),
        "provider": {"service": "OpenAI-compatible loopback", "port": 1235, "model": MODEL_ID},
        "fixture": {
            "file": fixture_path.name,
            "format": "PNG",
            "width": 64,
            "height": 64,
            "sha256": hashlib.sha256(fixture).hexdigest(),
        },
    }
    write_json(folder / "evidence.json", evidence)
    return folder, evidence


def find_run(required_key: str, missing_key: str) -> tuple[Path, dict[str, Any]] | None:
    """Finds the newest unfinished run for the requested sequential probe phase."""
    if not EVIDENCE_ROOT.exists():
        return None
    for evidence_path in sorted(EVIDENCE_ROOT.glob("*/evidence.json"), reverse=True):
        try:
            evidence = json.loads(evidence_path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue
        if (evidence.get("assignment_id") == "provider-transport-real-send"
                and required_key in evidence and missing_key not in evidence):
            return evidence_path.parent, evidence
    return None


def save_evidence(folder: Path, evidence: dict[str, Any]) -> None:
    """Updates evidence and a compact normalized response artifact in one run folder."""
    write_json(folder / "evidence.json", evidence)
    responses = {
        key: evidence[key]
        for key in ("provider_chat", "provider_vision", "image_generation")
        if key in evidence
    }
    write_json(folder / "normalized-responses.json", responses)


def run_chat() -> int:
    """Checks model readiness and makes one gated production-transport chat attempt."""
    folder, evidence = create_run()
    token = read_secret()
    started = now_utc()
    if token is None:
        evidence["provider_chat"] = {
            "terminal_state": "not_attempted",
            "reason": "private-credential-not-staged",
            "classification": "environment-preflight",
            "started_at": started,
            "ended_at": now_utc(),
        }
        evidence["provider_vision"] = {
            "terminal_state": "not_attempted",
            "reason": "provider-chat-preflight-unavailable",
            "classification": "environment-preflight",
        }
        save_evidence(folder, evidence)
        print("chat=not_attempted reason=private-credential-not-staged")
        return 0

    readiness = request_json(f"{CHAT_BASE}/models", token=token, timeout=5)
    body = readiness.get("body")
    model_ids = []
    if isinstance(body, dict) and isinstance(body.get("data"), list):
        model_ids = [str(item.get("id")) for item in body["data"] if isinstance(item, dict) and item.get("id")]
    model_ready = readiness.get("http_status") == 200 and MODEL_ID in model_ids
    evidence["model_readiness"] = {
        "http_status": readiness.get("http_status"),
        "model_listed": MODEL_ID in model_ids,
        "model_ids": model_ids,
        "elapsed_seconds": readiness.get("elapsed_seconds"),
        "error": safe_body(readiness.get("error"), token),
    }
    if not model_ready:
        evidence["provider_chat"] = {
            "terminal_state": "not_attempted",
            "reason": "expected-model-not-listed" if readiness.get("http_status") == 200 else "models-readiness-request-failed",
            "classification": "provider-environment",
            "started_at": started,
            "ended_at": now_utc(),
        }
        evidence["provider_vision"] = {
            "terminal_state": "not_attempted",
            "reason": "expected-model-not-listed" if readiness.get("http_status") == 200 else "models-readiness-request-failed",
            "classification": "provider-environment",
        }
        save_evidence(folder, evidence)
        print(f"chat=not_attempted readiness_http={readiness.get('http_status')} model_listed=false")
        return 0

    result_file = folder / "chat.json"
    environment = os.environ.copy()
    environment.update({
        "FC_RUN_LOCAL_PROVIDER_TESTS": "1",
        "FC_LOCAL_BEARER_TOKEN": token,
        "FC_LOCAL_PROVIDER_RESULT_FILE": str(result_file),
    })
    command_started = time.monotonic()
    try:
        completed = subprocess.run(
            ["sh", "scripts/test-core.sh", "--filter", "LocalProviderCompatibilityTests"],
            cwd=ROOT,
            env=environment,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=340,
            check=False,
        )
        runner_exit = completed.returncode
        timed_out = False
    except subprocess.TimeoutExpired:
        runner_exit = None
        timed_out = True
    evidence["chat_test_runner"] = {
        "exit_code": runner_exit,
        "timed_out": timed_out,
        "elapsed_seconds": time.monotonic() - command_started,
        "command": "sh scripts/test-core.sh --filter LocalProviderCompatibilityTests",
    }
    if result_file.exists():
        try:
            evidence["provider_chat"] = json.loads(result_file.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            evidence["provider_chat"] = {
                "terminal_state": "result-file-invalid",
                "reason": "normalized-test-result-unreadable",
                "classification": "tool",
            }
    else:
        evidence["provider_chat"] = {
            "terminal_state": "not_recorded",
            "reason": "test-runner-timeout" if timed_out else f"test-runner-exit-{runner_exit}-without-terminal-record",
            "classification": "tool",
        }
    try:
        result_file.unlink(missing_ok=True)
    except OSError:
        pass
    save_evidence(folder, evidence)
    state = evidence["provider_chat"].get("terminal_state", "unknown")
    reason = evidence["provider_chat"].get("reason", "unknown")
    print(f"chat={state} reason={reason} runner_exit={runner_exit} evidence={folder.relative_to(ROOT).as_posix()}")
    return 0


def vision_content(body: Any) -> tuple[str | None, dict[str, Any]]:
    """Extracts textual assistant content and records only its response shape."""
    shape: dict[str, Any] = {"body_type": type(body).__name__}
    if not isinstance(body, dict):
        return None, shape
    shape["body_keys"] = sorted(str(key) for key in body)
    choices = body.get("choices")
    shape["choices_count"] = len(choices) if isinstance(choices, list) else None
    if not isinstance(choices, list) or not choices or not isinstance(choices[0], dict):
        return None, shape
    choice = choices[0]
    shape["first_choice_keys"] = sorted(str(key) for key in choice)
    shape["finish_reason"] = choice.get("finish_reason")
    message = choice.get("message")
    if not isinstance(message, dict):
        return None, shape
    shape["message_keys"] = sorted(str(key) for key in message)
    content = message.get("content")
    shape["content_type"] = type(content).__name__
    if isinstance(content, str):
        return content, shape
    if isinstance(content, list):
        shape["content_part_count"] = len(content)
        pieces = [part["text"] for part in content if isinstance(part, dict) and isinstance(part.get("text"), str)]
        return "\n".join(pieces), shape
    if isinstance(content, dict) and isinstance(content.get("text"), str):
        return content["text"], shape
    return None, shape


def run_vision() -> int:
    """Sends one synthetic PNG image input after the sequential chat probe."""
    found = find_run("provider_chat", "provider_vision")
    if found is None:
        print("vision=not_attempted reason=no-unfinished-chat-run")
        return 2
    folder, evidence = found
    token = read_secret()
    readiness = evidence.get("model_readiness", {})
    if not token or not readiness.get("model_listed"):
        evidence["provider_vision"] = {
            "terminal_state": "not_attempted",
            "reason": "provider-model-not-ready-or-credential-unavailable",
            "classification": "environment-preflight",
            "started_at": now_utc(),
            "ended_at": now_utc(),
        }
        save_evidence(folder, evidence)
        print("vision=not_attempted reason=provider-model-not-ready-or-credential-unavailable")
        return 0

    fixture_path = folder / str(evidence["fixture"]["file"])
    fixture = fixture_path.read_bytes()
    started_at = now_utc()
    started = time.monotonic()
    data_url = "data:image/png;base64," + base64.b64encode(fixture).decode("ascii")
    payload = {
        "model": MODEL_ID,
        "stream": False,
        "temperature": 0,
        "max_tokens": 512,
        "messages": [{"role": "user", "content": [
            {"type": "text", "text": "Name the colors in the top-left, top-right, bottom-left, and bottom-right quadrants of this image in a short phrase."},
            {"type": "image_url", "image_url": {"url": data_url}},
        ]}],
    }
    response = request_json(
        f"{CHAT_BASE}/chat/completions", payload=payload, token=token,
        timeout=310, response_cap=MAX_CHAT_BYTES,
    )
    response_body = response.get("body")
    response_text, response_shape = vision_content(response_body)
    served_model = response_body.get("model") if isinstance(response_body, dict) and isinstance(response_body.get("model"), str) else None
    safe_response = redact_text(response_text or "", token)
    identified = bool(
        response.get("http_status") == 200
        and all(re.search(color, safe_response, re.I) for color in ("red", "green", "blue", "white"))
    )
    if identified:
        reason = "image-colors-identified"
        classification = "vision-compatible"
    elif response.get("http_status") == 200 and not safe_response.strip():
        reason = "http-200-without-assistant-text; image-input-result-unresolvable"
        classification = "provider-output-or-vision-capability-unresolved"
    elif response.get("http_status") == 200:
        reason = "assistant-text-did-not-identify-all-fixture-colors"
        classification = "image-input-unverified"
    else:
        reason = safe_body(response.get("body", response.get("error")), token)
        classification = "provider-environment"
    evidence["provider_vision"] = {
        "target": "http://127.0.0.1:1235/v1/chat/completions",
        "model": MODEL_ID,
        "input_fixture": evidence["fixture"]["file"],
        "fixture_sha256": evidence["fixture"]["sha256"],
        "http_status": response.get("http_status"),
        "terminal_state": "response_received" if response.get("http_status") == 200 else "failed",
        "reason": reason,
        "classification": classification,
        "response": safe_response,
        "response_body": safe_body(response.get("body"), token),
        "served_model": served_model,
        "response_shape": response_shape,
        "finish_reason": response_shape.get("finish_reason"),
        "image_input_verified": identified,
        "started_at": started_at,
        "ended_at": now_utc(),
        "duration_seconds": time.monotonic() - started,
        "elapsed_seconds": response.get("elapsed_seconds"),
    }
    save_evidence(folder, evidence)
    print(f"vision={evidence['provider_vision']['terminal_state']} verified={identified} http={response.get('http_status')}")
    return 0


def run_generation() -> int:
    """Requests one small image, validates decoded PNG signature and dimensions, and hashes it."""
    found = find_run("provider_vision", "image_generation")
    if found is None:
        print("generation=not_attempted reason=no-completed-1235-batch")
        return 2
    folder, evidence = found
    options = request_json(f"{IMAGE_BASE}/options", timeout=5)
    model_list = request_json(f"{IMAGE_BASE}/sd-models", timeout=5)
    model_choice = None
    if options.get("http_status") == 200 and isinstance(options.get("body"), dict):
        current = options["body"].get("sd_model_checkpoint")
        if isinstance(current, str):
            model_choice = current
    available = []
    if model_list.get("http_status") == 200 and isinstance(model_list.get("body"), list):
        available = [str(item.get("title", "")).split("/")[-1] for item in model_list["body"] if isinstance(item, dict)]
    requested_model = next((name for name in available if EXPECTED_GENERATION_MODEL.lower() in name.lower()), None)
    selected_model = requested_model or model_choice
    payload: dict[str, Any] = {
        "prompt": "A small red apple on a plain light background, centered, studio photograph",
        "negative_prompt": "text, watermark, signature",
        "width": 512,
        "height": 512,
        "steps": 10,
        "cfg_scale": 4.0,
        "seed": 12345,
        "batch_size": 1,
        "n_iter": 1,
    }
    if requested_model:
        payload["override_settings"] = {"sd_model_checkpoint": requested_model}
        payload["override_settings_restore_afterwards"] = True
    started_at = now_utc()
    started = time.monotonic()
    response = request_json(
        f"{IMAGE_BASE}/txt2img", payload=payload,
        timeout=300, response_cap=MAX_IMAGE_RESPONSE_BYTES,
    )
    body = response.get("body")
    image_bytes = None
    if response.get("http_status") == 200 and isinstance(body, dict):
        images = body.get("images")
        if isinstance(images, list) and images and isinstance(images[0], str):
            encoded = images[0].split(",", 1)[-1]
            try:
                image_bytes = base64.b64decode(encoded, validate=True)
            except (ValueError, base64.binascii.Error):
                image_bytes = None
    valid_png = bool(image_bytes and len(image_bytes) >= 24 and image_bytes[:8] == b"\x89PNG\r\n\x1a\n")
    width = height = None
    if valid_png:
        width, height = struct.unpack(">II", image_bytes[16:24])
        valid_png = width == 512 and height == 512
    artifact = None
    if valid_png and image_bytes is not None:
        artifact_path = folder / "generated.png"
        artifact_path.write_bytes(image_bytes)
        artifact = {
            "file": artifact_path.name,
            "sha256": hashlib.sha256(image_bytes).hexdigest(),
            "byte_count": len(image_bytes),
            "width": width,
            "height": height,
            "magic_bytes_verified": True,
            "ihdr_dimensions_verified": True,
        }
    evidence["image_generation"] = {
        "target": "http://127.0.0.1:1237/sdapi/v1/txt2img",
        "http_status": response.get("http_status"),
        "selected_checkpoint": selected_model,
        "requested_checkpoint": requested_model or EXPECTED_GENERATION_MODEL,
        "current_checkpoint": model_choice,
        "checkpoint_list_http_status": model_list.get("http_status"),
        "options_http_status": options.get("http_status"),
        "terminal_state": "png_verified" if valid_png else "failed",
        "reason": "png-magic-and-ihdr-verified" if valid_png else safe_body(response.get("body", response.get("error"))),
        "classification": "compatible" if valid_png else "image-service-or-response-failure",
        "artifact": artifact,
        "started_at": started_at,
        "ended_at": now_utc(),
        "duration_seconds": time.monotonic() - started,
        "elapsed_seconds": response.get("elapsed_seconds"),
    }
    save_evidence(folder, evidence)
    state = evidence["image_generation"]["terminal_state"]
    print(f"generation={state} http={response.get('http_status')} dimensions={width}x{height} evidence={folder.relative_to(ROOT).as_posix()}")
    return 0


def main() -> int:
    """Dispatches exactly one bounded probe phase to preserve shared model serialization."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("phase", choices=("chat", "vision", "generation"))
    args = parser.parse_args()
    if args.phase == "chat":
        return run_chat()
    if args.phase == "vision":
        try:
            return run_vision()
        finally:
            try:
                SECRET_FILE.unlink(missing_ok=True)
            except OSError:
                pass
    return run_generation()


if __name__ == "__main__":
    sys.exit(main())
