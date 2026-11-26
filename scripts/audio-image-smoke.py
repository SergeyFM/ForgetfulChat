#!/usr/bin/env python3
"""Run a synthetic image request during real native speech playback, optionally under a process-filtered trace."""
import base64
import importlib.util
import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import zlib

ROOT = Path(__file__).resolve().parent.parent
EVIDENCE = ROOT / "docs/development/evidence/audio-image-memory-20261124"


def load_module(name, filename):
    """Load an existing bounded project harness without invoking its command entry point."""
    spec = importlib.util.spec_from_file_location(name, ROOT / "scripts" / filename)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def synthetic_png():
    """Build a compact 1024px blue RGBA fixture in RAM, larger than the requested 512px size."""
    def chunk(kind, payload):
        """Encode one PNG chunk with its required length and CRC."""
        return struct.pack(">I", len(payload)) + kind + payload + struct.pack(">I", zlib.crc32(kind + payload))
    raw = (b"\x00" + b"\x00\x00\xff\xff" * 1024) * 1024
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 1024, 1024, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b"")


def main():
    """Reuse existing launch, privacy, speech-stop and native-menu checks with one concurrent image flow."""
    if "--trace" in sys.argv:
        sys.argv.remove("--trace")
        trace = load_module("audio_image_trace", "audio-trace.py")
        trace.SMOKE_SCRIPT = Path(__file__).resolve()
        trace.SMOKE_EVIDENCE_ROOT = EVIDENCE / "gui"
        trace.EVIDENCE_ROOT = EVIDENCE / "privacy"
        return trace.main()
    module = load_module("audio_image_smoke", "audio-smoke.py")
    png = synthetic_png()
    original_settings = module.settings_payload
    original_execute = module.execute_run
    observed = {}

    class Handler(module.AudioMockHandler):
        """Add only the bounded synthetic image endpoint to the existing chat/audio mock."""
        def do_POST(self):
            """Return one fixture image; all other routes retain the original validation and held-response checks."""
            if self.path != "/v1/images/generations":
                return super().do_POST()
            length = self._content_length()
            if length is None or length > 65536:
                self._reply(400, b"{}", "application/json")
                return
            body = self.rfile.read(length)
            try:
                request = json.loads(body)
            except ValueError:
                self._reply(400, b"{}", "application/json")
                return
            valid = request.get("prompt") == "SYNTHETIC_CONCURRENT_IMAGE" and request.get("size") == "512x512"
            self.journal.record({"kind": "image", "synthetic_prompt_match": valid, "request_bytes": len(body),
                                 "source_pixels": 1024 * 1024})
            payload = json.dumps({"data": [{"b64_json": base64.b64encode(png).decode("ascii")}]}).encode()
            self._reply(200 if valid else 400, payload if valid else b"{}", "application/json")

    def configure(journal, audio_bytes):
        """Bind one run's synthetic fixtures to its loopback server."""
        return type("BoundAudioImageHandler", (Handler,), {"journal": journal, "audio_bytes": audio_bytes})

    def settings_payload(port):
        """Add a loopback image profile at the unchanged 256 MiB allowance to the temporary settings only."""
        settings = json.loads(original_settings(port))
        image = json.loads(module.CHAT_FIXTURE.read_text())["imageProvider"]
        image.update(baseURL=f"http://127.0.0.1:{port}/v1", responseFormat="b64json")
        settings.update(imageProvider=image, defaultImageProviderID=image["id"], sessionMemoryLimitMiB=256)
        payload = json.dumps(settings, sort_keys=True).encode()
        # Persisted enum spelling differs from the provider's response_format wire spelling.
        if "--bundle" in sys.argv:
            cli = Path(sys.argv[sys.argv.index("--bundle") + 1]) / "Contents/MacOS/ForgetfulChatConfig"
            with tempfile.TemporaryDirectory(prefix="forgetfulchat-combined-fixture-") as scratch:
                fixture = Path(scratch) / "settings.json"
                fixture.write_bytes(payload)
                fixture.chmod(0o600)
                result = subprocess.run([str(cli), "validate", str(fixture)], capture_output=True, timeout=10)
                if result.returncode != 0:
                    raise module.SmokeError("combined-fixture-validation")
        return payload

    original_driver_json = module.driver_json

    def driver_json(driver, *arguments, **kwargs):
        """Retain the native overlap assertion instead of relying only on request success."""
        result = original_driver_json(driver, *arguments, **kwargs)
        if arguments and arguments[0] == "play":
            assert result.get("image_completed_during_speech") is True
            observed["image_completed_during_native_speech"] = True
        return result

    def execute_run(*args, **kwargs):
        """Add actual image request and native-overlap metadata to the normal GUI/privacy evidence packet."""
        result = original_execute(*args, **kwargs)
        journal = [json.loads(line) for line in (args[-1] / "mock-journal.jsonl").read_text().splitlines()]
        images = [record for record in journal if record.get("kind") == "image"]
        assert len(images) == 1 and images[0]["synthetic_prompt_match"]
        result["mock"]["image_requests"] = 1
        result["actions"].update(observed)
        return result

    module.configure_handler = configure
    module.settings_payload = settings_payload
    module.driver_json = driver_json
    module.execute_run = execute_run
    module.EVIDENCE_ROOT = EVIDENCE / "gui"
    source = (ROOT / "scripts/audio-smoke-driver.swift").read_text()
    marker = '        guard let stop = findElement(in: app, identifier: "audio-stop-button") else { throw DriverFailure.stopButton }'
    checks = '''        let originalDeletes = Set(matchingIdentifiers(in: app, prefix: "delete-message-"))
        guard let composer = findElement(in: app, predicate: {
            stringAttribute($0, kAXRoleAttribute) == kAXTextAreaRole && stringAttribute($0, kAXValueAttribute) == ""
        }), let send = findElement(in: app, predicate: {
            identifier($0) == "chat-send-button" ||
                (stringAttribute($0, kAXRoleAttribute) == kAXButtonRole && title($0) == "Send")
        }),
              AXUIElementSetAttributeValue(composer, kAXValueAttribute as CFString,
                  "/imagine SYNTHETIC_CONCURRENT_IMAGE" as CFString) == .success else {
            throw DriverFailure.action("parallel-image-composer")
        }
        try press(send, stage: "parallel-image-send")
        guard waitForElement(in: app, seconds: 5, predicate: {
            title($0) == "Generated image" && stringAttribute($0, kAXRoleAttribute) == kAXButtonRole
        }) != nil,
              currentStatus(app).localizedCaseInsensitiveContains("speaking") else {
            throw DriverFailure.action("image-completed-during-speech")
        }
        let addedDeletes = Set(matchingIdentifiers(in: app, prefix: "delete-message-")).subtracting(originalDeletes)
        guard addedDeletes.count == 2 else { throw DriverFailure.action("parallel-image-turns") }
        for id in addedDeletes {
            if let button = findElement(in: app, identifier: id) { try press(button, stage: "remove-synthetic-image-turn") }
        }
'''
    assert marker in source
    source = source.replace(marker, checks + marker, 1)
    source = source.replace('"speaker_pressed": true,\n            "speaker_answer_count": speakerCount,',
                            '"speaker_pressed": true, "image_completed_during_speech": true,\n            "speaker_answer_count": speakerCount,', 1)
    with tempfile.TemporaryDirectory(prefix="forgetfulchat-audio-image-driver-source-") as temporary:
        path = Path(temporary) / "audio-image-driver.swift"
        path.write_text(source)
        module.DRIVER_SOURCE = path
        return module.main()


if __name__ == "__main__":
    raise SystemExit(main())
