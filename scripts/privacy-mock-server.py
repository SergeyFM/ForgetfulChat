#!/usr/bin/env python3
"""Deterministic, local-only OpenAI-compatible privacy test server."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import struct
import time
import zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

MAX_REQUEST_BYTES = 2 * 1024 * 1024
MAX_ASSET_BYTES = 64 * 1024 * 1024
PNG_CANARY = b"PRIVACY_CANARY_GENERATED_IMAGE_010"
FILE_CANARY = b"PRIVACY_CANARY_FILE_BYTES_011"
PRIV01_CANARIES = {
    "chat1": {
        "native": "PRIVACY_CANARY_PRIV01_CHAT1_NATIVE",
        "tagged": "PRIVACY_CANARY_PRIV01_CHAT1_TAGGED",
        "code": "PRIVACY_CANARY_PRIV01_CHAT1_CODE",
        "file": "PRIVACY_CANARY_PRIV01_CHAT1_FILE",
        "file_bytes": b"PRIVACY_CANARY_PRIV01_CHAT1_FILE_BYTES",
        "image": "PRIVACY_CANARY_PRIV01_CHAT1_IMAGE",
        "image_bytes": b"PRIVACY_CANARY_PRIV01_CHAT1_IMAGE_BYTES",
    },
    "chat2": {
        "native": "PRIVACY_CANARY_PRIV01_CHAT2_NATIVE",
        "tagged": "PRIVACY_CANARY_PRIV01_CHAT2_TAGGED",
        "code": "PRIVACY_CANARY_PRIV01_CHAT2_CODE",
        "file": "PRIVACY_CANARY_PRIV01_CHAT2_FILE",
        "file_bytes": b"PRIVACY_CANARY_PRIV01_CHAT2_FILE_BYTES",
        "image": "PRIVACY_CANARY_PRIV01_CHAT2_IMAGE",
        "image_bytes": b"PRIVACY_CANARY_PRIV01_CHAT2_IMAGE_BYTES",
    },
}


def png_chunk(kind: bytes, payload: bytes) -> bytes:
    """Encodes one PNG chunk with its required CRC."""
    crc = zlib.crc32(kind + payload) & 0xFFFFFFFF
    return struct.pack(">I", len(payload)) + kind + payload + struct.pack(">I", crc)


def deterministic_png(variant: str = "default") -> bytes:
    """Creates a valid one-pixel PNG with a harmless synthetic tEXt canary."""
    signature = b"\x89PNG\r\n\x1a\n"
    header = struct.pack(">IIBBBBB", 1, 1, 8, 6, 0, 0, 0)
    selected = PRIV01_CANARIES.get(variant)
    text_canary = selected["image_bytes"] if selected else PNG_CANARY
    text = b"Comment\x00" + text_canary
    pixels = zlib.compress(b"\x00\x22\x66\xaa\xff")
    return (signature + png_chunk(b"IHDR", header) + png_chunk(b"tEXt", text)
            + png_chunk(b"IDAT", pixels) + png_chunk(b"IEND", b""))


def deterministic_file(variant: str = "default") -> bytes:
    """Returns fixed synthetic file bytes without credentials or user content."""
    selected = PRIV01_CANARIES.get(variant)
    canary = selected["file_bytes"] if selected else FILE_CANARY
    return canary + b"\n" + bytes(range(64))


def sse_frame(delta: dict) -> bytes:
    """Serializes one compact OpenAI-compatible SSE data frame."""
    payload = {"choices": [{"index": 0, "delta": delta, "finish_reason": None}]}
    return ("data: " + json.dumps(payload, separators=(",", ":")) + "\n\n").encode("utf-8")


class PrivacyHandler(BaseHTTPRequestHandler):
    """Serves synthetic fixtures and logs only method, allow-listed path and status."""

    server_version = "PrivacyMock/1.0"
    sys_version = ""

    def log_message(self, _format: str, *_args: object) -> None:
        # BaseHTTPRequestHandler logs request lines, which may include user data.
        return

    def log_request(self, code: int = -1, _size: int = -1) -> None:
        path = urlsplit(self.path).path
        allowed = {
            "/__health", "/v1/models", "/v1/chat/completions",
            "/v1/images/generations", "/assets/img-NEXT.png",
            "/assets/file-NEXT.txt", "/assets/file-NEXT.bin", "/assets/big.bin",
            "/assets/big.txt", "/assets/chunked.txt",
        }
        safe_path = path if path in allowed else "/other"
        self._log_record("{}\t{}\t{}\n".format(self.command, safe_path, int(code)))

    def _log_stream_body(self, body: bytes) -> None:
        """Record completed mock SSE writes without storing response text or request data."""
        self._log_record("SSE_BODY_SENT\t{}\t{}\t{:.6f}\n".format(
            len(body), hashlib.sha256(body).hexdigest(), time.time()))

    def _log_record(self, record: str) -> None:
        """Persist one sanitized event to the run's journal."""
        try:
            with open(self.server.log_file, "a", encoding="ascii") as log:
                log.write(record)
                log.flush()
                os.fsync(log.fileno())
        except OSError:
            # Logging failure must not expose request data via a default logger.
            return

    def _reply(self, status: int, body: bytes, content_type: str = "application/json") -> None:
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)
        self.close_connection = True

    def _read_body(self) -> bytes | None:
        raw_length = self.headers.get("Content-Length")
        if raw_length is None:
            self._reply(411, b'{"error":{"message":"content-length-required"}}')
            return None
        try:
            length = int(raw_length)
        except ValueError:
            self._reply(400, b'{"error":{"message":"invalid-content-length"}}')
            return None
        if length < 0:
            self._reply(400, b'{"error":{"message":"invalid-content-length"}}')
            return None
        if length > MAX_REQUEST_BYTES:
            # Read only one byte beyond the limit; never allocate based on an untrusted length.
            self.rfile.read(MAX_REQUEST_BYTES + 1)
            self._reply(413, b'{"error":{"message":"request-too-large"}}')
            return None
        body = self.rfile.read(length)
        if len(body) != length:
            self._reply(400, b'{"error":{"message":"incomplete-request"}}')
            return None
        return body

    def _scenario(self, body: bytes) -> str:
        """Uses an explicit scenario header first, otherwise deterministic body selectors."""
        header = self.headers.get("X-Privacy-Scenario")
        if header is not None:
            value = header.strip().lower()
            return value if value in {"ok", "err429", "err401", "err500", "err-echo", "chunked", "slow", "img"} else "ok"
        selectors = (
            (b"PRIVSCN-429", "err429"),
            (b"PRIVSCN-401", "err401"),
            (b"PRIVSCN-ECHO", "err-echo"),
            (b"PRIVSCN-CHUNKED", "chunked"),
            (b"PRIVSCN-SLOW", "slow"),
            (b"PRIVSCN-ERR", "err500"),
            (b"PRIVSCN-IMG", "img"),
        )
        return next((scenario for token, scenario in selectors if token in body), "ok")

    @staticmethod
    def _variant(body: bytes) -> str:
        """Selects one of the two fixed PRIV-01 fixture variants from request text."""
        if b"PRIVACY_CANARY_PRIV01_CHAT1" in body:
            return "chat1"
        if b"PRIVACY_CANARY_PRIV01_CHAT2" in body:
            return "chat2"
        return "default"

    def do_GET(self) -> None:  # noqa: N802 - BaseHTTPRequestHandler interface
        """Serve model discovery and deterministic local asset fixtures."""
        parsed = urlsplit(self.path)
        if parsed.path == "/__health":
            self._reply(200, b"ok\n", "text/plain; charset=utf-8")
            return
        if parsed.path == "/v1/models":
            body = json.dumps({"data": [{"id": "mock-chat", "object": "model"}]}, separators=(",", ":")).encode()
            self._reply(200, body)
            return
        if parsed.path == "/assets/img-NEXT.png":
            query = parse_qs(parsed.query, keep_blank_values=True)
            variant = query.get("variant", ["default"])[0]
            self._reply(200, deterministic_png(variant), "image/png")
            return
        if parsed.path in {"/assets/file-NEXT.txt", "/assets/file-NEXT.bin"}:
            query = parse_qs(parsed.query, keep_blank_values=True)
            variant = query.get("variant", ["default"])[0]
            content_type = "text/plain; charset=utf-8" if parsed.path.endswith(".txt") else "application/octet-stream"
            self._reply(200, deterministic_file(variant), content_type)
            return
        if parsed.path in {"/assets/big.bin", "/assets/big.txt", "/assets/chunked.txt"}:
            query = parse_qs(parsed.query, keep_blank_values=True)
            try:
                size = int(query.get("size", ["0"])[0])
            except ValueError:
                self._reply(400, b"invalid-size", "text/plain; charset=utf-8")
                return
            if size < 0 or size > MAX_ASSET_BYTES:
                self._reply(413, b"asset-size-out-of-range", "text/plain; charset=utf-8")
                return
            chunked = query.get("chunked", ["0"])[0] == "1"
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            if chunked:
                self.send_header("Transfer-Encoding", "chunked")
            else:
                self.send_header("Content-Length", str(size))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            block = bytes(range(256)) * 2048
            remaining = size
            while remaining:
                part = block[:min(len(block), remaining)]
                try:
                    if chunked:
                        self.wfile.write(("{:X}\r\n".format(len(part))).encode("ascii") + part + b"\r\n")
                        self.wfile.flush()
                    else:
                        self.wfile.write(part)
                except (BrokenPipeError, ConnectionResetError):
                    break
                remaining -= len(part)
            if chunked and remaining == 0:
                self.wfile.write(b"0\r\n\r\n")
            self.close_connection = True
            return
        self._reply(404, b'{"error":{"message":"not-found"}}')

    def do_POST(self) -> None:  # noqa: N802 - BaseHTTPRequestHandler interface
        parsed = urlsplit(self.path)
        if parsed.path not in {"/v1/chat/completions", "/v1/images/generations"}:
            self._reply(404, b'{"error":{"message":"not-found"}}')
            return
        body = self._read_body()
        if body is None:
            return
        scenario = self._scenario(body)
        if scenario == "err429":
            self.send_response(429)
            self.send_header("Content-Type", "application/json")
            self.send_header("Retry-After", "60")
            payload = b'{"error":{"message":"synthetic-rate-limit"}}'
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            self.close_connection = True
            return
        if scenario == "err401":
            self._reply(401, b'{"error":{"message":"synthetic-unauthorized"}}')
            return
        if scenario == "err500":
            self._reply(500, b'{"error":{"message":"synthetic-server-error"}}')
            return
        if scenario == "err-echo":
            try:
                payload = json.loads(body)
                user_messages = [message.get("content") for message in payload.get("messages", [])
                                if isinstance(message, dict) and message.get("role") == "user"]
                latest = user_messages[-1] if user_messages else ""
                if isinstance(latest, list):
                    latest = " ".join(part.get("text", "") for part in latest if isinstance(part, dict))
                excerpt = latest[:128] if isinstance(latest, str) else ""
            except (ValueError, TypeError):
                excerpt = "synthetic-unparseable-request"
            payload = json.dumps({"error": {"message": "synthetic-echo:" + excerpt}}, separators=(",", ":")).encode()
            self._reply(500, payload)
            return
        if parsed.path == "/v1/images/generations":
            variant = self._variant(body)
            query = "?sig=fixed&variant=" + variant
            url = "http://127.0.0.1:{}/assets/img-NEXT.png{}".format(self.server.server_port, query)
            response = {"created": 0, "data": [{"url": url}]}
            self._reply(200, json.dumps(response, separators=(",", ":")).encode())
            return

        if scenario == "chunked":
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Transfer-Encoding", "chunked")
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            frames = self._frames(body)
            for frame in frames:
                self.wfile.write(("{:X}\r\n".format(len(frame))).encode("ascii") + frame + b"\r\n")
                self.wfile.flush()
            self.wfile.write(b"0\r\n\r\n")
            self._log_stream_body(b"".join(frames))
            self.close_connection = True
            return

        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-store")
        frames = self._frames(body)
        payload = b"".join(frames)
        if scenario != "slow":
            self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        if scenario == "slow":
            for frame in frames:
                self.wfile.write(frame)
                self.wfile.flush()
                time.sleep(1)
            self._log_stream_body(payload)
            return
        self.wfile.write(payload)
        self._log_stream_body(payload)
        self.close_connection = True

    def _frames(self, body: bytes = b"") -> list[bytes]:
        """Builds deterministic thought, code, image and selected asset-limit frames."""
        variant = self._variant(body)
        values = PRIV01_CANARIES.get(variant, {
            "native": "PRIVACY_CANARY_NATIVE_THOUGHT_004",
            "tagged": "PRIVACY_CANARY_TAGGED_THOUGHT_005",
            "code": "PRIVACY_CANARY_ATTACHMENT_BYTES_008",
            "file": "PRIVACY_CANARY_FILE_BYTES_011",
            "image": "PRIVACY_CANARY_GENERATED_IMAGE_010",
        })
        file_url = "http://127.0.0.1:{}/assets/file-NEXT.txt?sig=fixed&variant={}".format(
            self.server.server_port, variant
        )
        if b"PRIVSCN-BIG-ASSET" in body:
            file_url = "http://127.0.0.1:{}/assets/big.txt?size=33554433".format(
                self.server.server_port
            )
        elif b"PRIVSCN-CHUNKED-ASSET" in body:
            file_url = "http://127.0.0.1:{}/assets/chunked.txt?size=33554433&chunked=1".format(
                self.server.server_port
            )
        image_url = "http://127.0.0.1:{}/assets/img-NEXT.png?sig=fixed&variant={}".format(
            self.server.server_port, variant
        )
        content = (
            "PRIVACY_CANARY_ASSISTANT_003 <thinking>{tagged}</thinking>\n"
            "```text\n{code}\n```\n"
            "[{file}]({file_url})\n"
            "![{image}]({image_url})"
        ).format(
            tagged=values["tagged"], code=values["code"], file=values["file"],
            file_url=file_url, image=values["image"], image_url=image_url,
        )
        return [
            sse_frame({"reasoning_content": values["native"]}),
            sse_frame({"content": content}),
            sse_frame({"image_url": {"url": image_url}}),
            b"data: {\"choices\":[{\"index\":0,\"delta\":{},\"finish_reason\":\"stop\"}]}\n\n",
            b"data: [DONE]\n\n",
        ]

    def do_HEAD(self) -> None:  # noqa: N802 - BaseHTTPRequestHandler interface
        self._reply(405, b"")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", nargs="?", type=int, help="bind port (0 selects an available port)")
    parser.add_argument("log_file", nargs="?", help="append-only sanitized request log")
    parser.add_argument("--port", dest="option_port", type=int, help="bind port (default 8899)")
    parser.add_argument("--log-file", "--log", dest="option_log_file", help="append-only sanitized request log")
    args = parser.parse_args()
    port = args.option_port if args.option_port is not None else (args.port if args.port is not None else 8899)
    log_file = args.option_log_file or args.log_file
    if port < 0 or port > 65535 or not log_file:
        parser.error("provide a valid port and a log file")
    server = ThreadingHTTPServer(("127.0.0.1", port), PrivacyHandler)
    server.daemon_threads = True
    server.log_file = log_file
    print("READY {}".format(server.server_port), flush=True)
    try:
        server.serve_forever(poll_interval=0.2)
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
