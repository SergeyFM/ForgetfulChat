#!/usr/bin/env python3
"""Observe synthetic app requests to real loopback models without recording prompts, credentials or image bytes."""
import argparse
import base64
import hashlib
import http.client
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import struct
import threading

MAX_REQUEST = 10 * 1024 * 1024
MAX_RESPONSE = 32 * 1024 * 1024


def returned_png_dimensions(body):
    """Read PNG dimensions from a bounded image API response without retaining image bytes."""
    try:
        payload = json.loads(body)
        if payload.get('type') == 'image' and isinstance(payload.get('data'), str):
            encoded = payload['data']
        else:
            entries = payload.get('images') or payload.get('data') or []
            encoded = next((item.get('b64_json') or item.get('image') if isinstance(item, dict)
                            else item for item in entries if isinstance(item, (dict, str))), None)
        if not isinstance(encoded, str):
            return None
        png = base64.b64decode(encoded, validate=False)
        if len(png) < 24 or png[:8] != b'\x89PNG\r\n\x1a\n' or png[12:16] != b'IHDR':
            return None
        width, height = struct.unpack('>II', png[16:24])
        return [width, height] if width > 0 and height > 0 else None
    except (ValueError, TypeError, KeyError, struct.error):
        return None


class ObservationHandler(BaseHTTPRequestHandler):
    """Forwards only approved loopback chat/image APIs and records bounded payload metadata."""

    def log_message(self, *args):
        """Suppress default HTTP diagnostics, which can expose arbitrary request paths."""

    def record(self, value):
        """Append a metadata-only event under the shared journal lock."""
        with self.server.journal_lock:
            with open(self.server.journal, 'a', encoding='utf-8') as output:
                output.write(json.dumps(value, sort_keys=True) + '\n')

    def do_GET(self):
        """Forward explicit real model discovery while recording only bounded model count/capacity metadata."""
        if self.path != '/v1/models':
            self.send_error(404)
            return
        connection = http.client.HTTPConnection('127.0.0.1', 1235, timeout=30)
        try:
            self.record({'event': 'request', 'kind': 'models'})
            connection.request('GET', self.path, headers={'Accept': 'application/json'})
            response = connection.getresponse()
            body = response.read(1024 * 1024 + 1)
            if len(body) > 1024 * 1024:
                raise ValueError('metadata cap')
            self.send_response(response.status)
            self.send_header('Content-Type', 'application/json')
            self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            parsed = json.loads(body) if response.status == 200 else {}
            selected = next((m for m in parsed.get('data', []) if m.get('id') == 'Qwen3.8-27B-U-MLX-8bit:no-mtp'), {})
            self.record({'event': 'response', 'kind': 'models', 'status': response.status,
                         'model_count': len(parsed.get('data', [])), 'selected_context_window': selected.get('max_model_len')})
        except (OSError, ValueError, http.client.HTTPException):
            self.record({'event': 'interrupted', 'kind': 'models'})
        finally:
            connection.close()
            self.close_connection = True

    def do_POST(self):
        """Forward a bounded synthetic request to a fixed loopback model and stream its response."""
        route = {
            '/v1/chat/completions': (1235, 'chat'),
            '/sdapi/v1/txt2img': (1237, 'image'),
            '/v1/images/generations': (8420, 'image'),
            '/mfluxible/v1/images/generations': (8420, 'image'),
        }.get(self.path)
        try:
            length = int(self.headers.get('Content-Length', '0'))
        except ValueError:
            self.send_error(400)
            return
        if route is None or not 0 < length <= MAX_REQUEST:
            self.send_error(400)
            return
        body = self.rfile.read(length)
        if len(body) != length:
            return
        try:
            payload = json.loads(body)
        except (ValueError, UnicodeError):
            self.send_error(400)
            return
        port, kind = route
        event = {'event': 'request', 'kind': kind}
        if kind == 'image':
            prompt = payload.get('prompt', '')
            event.update(prompt_sha256=hashlib.sha256(prompt.encode()).hexdigest(), seed=payload.get('seed'),
                         width=payload.get('width'), height=payload.get('height'), size=payload.get('size'),
                         steps=payload.get('steps'), guidance=payload.get('guidance', payload.get('cfg_scale')),
                         stream=payload.get('stream'), api_path=self.path)
        else:
            messages = payload.get('messages', [])
            event.update(model=payload.get('model'), message_count=len(messages),
                         output_limit=payload.get('max_completion_tokens', payload.get('max_tokens')),
                         advertised_tools=[tool.get('function', {}).get('name') for tool in payload.get('tools', [])],
                         tool_choice=payload.get('tool_choice'),
                         user_sha256=[hashlib.sha256(str(m.get('content', '')).encode()).hexdigest()
                                      for m in messages if m.get('role') == 'user'],
                         system_sha256=[hashlib.sha256(str(m.get('content', '')).encode()).hexdigest()
                                        for m in messages if m.get('role') == 'system'])
        self.record(event)
        connection = http.client.HTTPConnection('127.0.0.1', port, timeout=600)
        sent_headers = False
        response_body = bytearray()
        try:
            # The fixture uses auth none. No incoming headers or credentials are forwarded.
            connection.request('POST', self.path, body, {'Content-Type': 'application/json', 'Accept': '*/*'})
            response = connection.getresponse()
            self.send_response(response.status)
            self.send_header('Content-Type', response.getheader('Content-Type', 'application/json'))
            self.send_header('Cache-Control', 'no-store')
            self.end_headers()
            sent_headers = True
            digest = hashlib.sha256()
            total = 0
            while True:
                chunk = response.read1(16384)
                if not chunk:
                    break
                total += len(chunk)
                if total > MAX_RESPONSE:
                    raise ValueError('response cap')
                digest.update(chunk)
                response_body.extend(chunk)
                self.wfile.write(chunk)
                self.wfile.flush()
            self.record({'event': 'response', 'kind': kind, 'status': response.status,
                         'bytes': total, 'sha256': digest.hexdigest(),
                         'image_dimensions': returned_png_dimensions(response_body) if kind == 'image' else None})
        except (OSError, ValueError, http.client.HTTPException):
            self.record({'event': 'interrupted', 'kind': kind})
            if not sent_headers:
                self.send_error(502)
        finally:
            connection.close()
            self.close_connection = True


def main():
    """Bind an ephemeral loopback port; leave real model services under the operator's control."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--journal', required=True)
    args = parser.parse_args()
    server = ThreadingHTTPServer(('127.0.0.1', 0), ObservationHandler)
    server.daemon_threads = True
    server.journal = args.journal
    server.journal_lock = threading.Lock()
    print('READY', server.server_port, flush=True)
    server.serve_forever()


if __name__ == '__main__':
    main()
