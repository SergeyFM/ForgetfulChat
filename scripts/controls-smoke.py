#!/usr/bin/env python3
"""Verify configurable image limits and TTS voice discovery with an isolated native GUI and optional trace."""
import importlib.util
import json
from pathlib import Path
import sys
import tempfile

ROOT = Path(__file__).resolve().parent.parent
EVIDENCE = ROOT / "docs/development/evidence/controls-20261124"


def load(name, path):
    """Load the existing bounded harness without invoking its entry point."""
    spec = importlib.util.spec_from_file_location(name, ROOT / "scripts" / path)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def main():
    """Keep all fixtures synthetic and delegate lifecycle/privacy checks to the proven audio harness."""
    if "--trace" in sys.argv:
        sys.argv.remove("--trace")
        trace = load("controls_trace", "audio-trace.py")
        trace.SMOKE_SCRIPT = Path(__file__).resolve()
        trace.SMOKE_EVIDENCE_ROOT = EVIDENCE / "gui"
        trace.EVIDENCE_ROOT = EVIDENCE / "privacy"
        return trace.main()
    module = load("controls_audio_smoke", "audio-smoke.py")
    original_execute = module.execute_run
    original_driver = module.driver_json
    observed = {}

    class Handler(module.AudioMockHandler):
        """Serve a small ordered voice list alongside the unchanged synthetic speech/chat routes."""
        def do_GET(self):
            """Return voices only for the configured discovery path; never synthesize from this action."""
            if self.path == "/v1/audio/voices":
                self.journal.record({"kind": "voices", "response_count": 2})
                self._reply(200, b'{"voices":["M1","F1"]}', "application/json")
            else:
                super().do_GET()

    def configure(journal, audio_bytes):
        """Bind the synthetic fixtures to this run's loopback listener."""
        return type("ControlsHandler", (Handler,), {"journal": journal, "audio_bytes": audio_bytes})

    def driver_json(driver, *arguments, **kwargs):
        """Require the new assertions to survive into the final sanitized result."""
        result = original_driver(driver, *arguments, **kwargs)
        if arguments and arguments[0] == "settings":
            for key in ("configured_limit_edited", "voices_discovered", "current_voice_retained", "speech_grouping_visible"):
                assert result.get(key) is True
                observed[key] = True
        return result

    def execute_run(*args, **kwargs):
        """Verify one explicit GET and attach the native controls assertions to the result packet."""
        result = original_execute(*args, **kwargs)
        events = [json.loads(line) for line in (args[-1] / "mock-journal.jsonl").read_text().splitlines()]
        assert sum(event.get("kind") == "voices" for event in events) == 1
        result["actions"].update(observed)
        result["mock"]["voice_discovery_requests"] = 1
        return result

    source = (ROOT / "scripts/audio-smoke-driver.swift").read_text()
    marker = '        guard let addTTS = waitForElement(in: app, seconds: 5, predicate: { element in'
    checks = '''        guard let appearance = findElement(in: app, predicate: { title($0) == "Appearance & Behavior" }) else {
            throw DriverFailure.action("controls-appearance")
        }
        try press(appearance, stage: "controls-open-behavior")
        guard let limit = waitForElement(in: app, seconds: 3, predicate: { identifier($0) == "settings-image-batch-limit" }),
              stringAttribute(limit, kAXValueAttribute) == "99",
              AXUIElementSetAttributeValue(limit, kAXValueAttribute as CFString, "20" as CFString) == .success else {
            throw DriverFailure.action("configured-image-limit")
        }
        guard let providers = findElement(in: app, predicate: { title($0) == "Providers" }) else {
            throw DriverFailure.action("controls-providers")
        }
        try press(providers, stage: "controls-return-providers")
        guard let row = findElement(in: app, identifier: "settings-audio-provider-B5274B40-E0C8-41A4-B6A4-E8A0480271E1"),
              let position = copyAttribute(row, kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID() else {
            throw DriverFailure.action("controls-tts-row")
        }
        var point = CGPoint.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point) else { throw DriverFailure.action("controls-tts-point") }
        click(at: CGPoint(x: point.x + 15, y: point.y + 12), button: .left, count: 1)
        guard let discover = waitForElement(in: app, seconds: 3, predicate: { identifier($0) == "audio-discover-voices" }),
              findElement(in: app, identifier: "audio-sentences-per-chunk") != nil else {
            throw DriverFailure.action("controls-speech-options")
        }
        try press(discover, stage: "discover-voices")
        guard waitForPredicate(in: app, seconds: 5, predicate: {
            findElement(in: app, predicate: {
                (stringAttribute($0, kAXValueAttribute) ?? title($0) ?? "").contains("Found 2 voices")
            }) != nil
        }), let picker = findElement(in: app, identifier: "audio-voice-picker"),
              (stringAttribute(picker, kAXValueAttribute) ?? "").contains("F1") else {
            throw DriverFailure.action("controls-discovery-preserves-voice")
        }
'''
    assert source.count(marker) == 1
    source = source.replace(marker, checks + marker)
    source = source.replace('"settings_saved": false',
        '"settings_saved": false, "configured_limit_edited": true, "voices_discovered": true, "current_voice_retained": true, "speech_grouping_visible": true')
    module.configure_handler = configure
    module.driver_json = driver_json
    module.execute_run = execute_run
    module.EVIDENCE_ROOT = EVIDENCE / "gui"
    with tempfile.TemporaryDirectory(prefix="forgetfulchat-controls-driver-source-") as temporary:
        path = Path(temporary) / "controls-driver.swift"
        path.write_text(source)
        module.DRIVER_SOURCE = path
        return module.main()


if __name__ == "__main__":
    raise SystemExit(main())
