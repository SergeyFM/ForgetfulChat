#!/usr/bin/env python3
"""Serve deterministic long thoughts and image responses for isolated chat-usability GUI checks."""
import argparse
import base64
import importlib.util
import json
from pathlib import Path
import time
from http.server import ThreadingHTTPServer
from urllib.parse import urlsplit

spec = importlib.util.spec_from_file_location("privacy_fixture", Path(__file__).with_name("privacy-mock-server.py"))
fixture = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fixture)


class UsabilityHandler(fixture.PrivacyHandler):
    """Reuses bounded synthetic image routes while streaming enough thoughts to exceed the viewport."""

    def do_POST(self):
        """Emit synthetic SSE chunks and never retain the incoming prompt or credentials."""
        if urlsplit(self.path).path == "/sdapi/v1/txt2img":
            body = self._read_body()
            if body is None:
                return
            seed = json.loads(body).get("seed")
            if isinstance(seed, int) and 0 <= seed <= 2**31 - 1:
                self._log_record(f"SYNTHETIC_IMAGE_SEED {seed}\n")
            response = {"images": [base64.b64encode(fixture.deterministic_png()).decode("ascii")]}
            self._reply(200, json.dumps(response).encode())
            return
        if urlsplit(self.path).path != "/v1/chat/completions":
            return super().do_POST()
        body = self._read_body()
        if body is None:
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        try:
            for index in range(60):
                text = "".join(f"Synthetic thought {index * 5 + line}: comparing composition, light and color.\n" for line in range(5))
                self.wfile.write(fixture.sse_frame({"reasoning_content": text}))
                self.wfile.flush()
                time.sleep(0.08)
            answer = "A blue bicycle beside a brick wall in warm evening light.\n\nUse a simple composition and soft shadows.\n\n**Details:** blue frame, red brick, natural light."
            self.wfile.write(fixture.sse_frame({"content": answer}))
            self.wfile.write(b'data: {"choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n')
            self.wfile.flush()
            self._log_record("USABILITY_LONG_THOUGHT_COMPLETE chunks=60 lines=300\n")
        except (BrokenPipeError, ConnectionResetError):
            self._log_record("USABILITY_CLIENT_CANCELED\n")
        self.close_connection = True


def main():
    """Bind loopback only, announce the assigned port, and keep logs metadata-only."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=0)
    parser.add_argument("--log-file", required=True)
    args = parser.parse_args()
    server = ThreadingHTTPServer(("127.0.0.1", args.port), UsabilityHandler)
    server.daemon_threads = True
    server.log_file = args.log_file
    print("READY", server.server_port, flush=True)
    try:
        server.serve_forever(poll_interval=0.2)
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
