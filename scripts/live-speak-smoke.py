#!/usr/bin/env python3
"""Exercise right-click Speak before stream completion, Settings continuity and labelled numeric audio fields."""
import importlib.util
import json
from pathlib import Path
import sys
import tempfile

ROOT = Path(__file__).resolve().parent.parent
EVIDENCE = ROOT / "docs/development/evidence/live-speak-20261124"


def load(name, filename):
    """Load an existing bounded synthetic harness without invoking its entry point."""
    spec = importlib.util.spec_from_file_location(name, ROOT / "scripts" / filename)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def main():
    """Reuse established lifecycle, menu, settings and privacy checks with one held initial stream."""
    if "--trace" in sys.argv:
        sys.argv.remove("--trace")
        trace = load("live_speak_trace", "audio-trace.py")
        trace.SMOKE_SCRIPT = Path(__file__).resolve()
        trace.SMOKE_EVIDENCE_ROOT = EVIDENCE / "gui"
        trace.EVIDENCE_ROOT = EVIDENCE / "privacy"
        return trace.main()
    module = load("live_speak_audio", "audio-smoke.py")
    original_settings = module.settings_payload
    original_driver = module.driver_json
    original_execute = module.execute_run
    observed = {}
    hold_stream = "--validate-harness" not in sys.argv

    class Handler(module.AudioMockHandler):
        """Hold the remainder of chat until explicit Speak admits its first synthesis request."""
        def _reply(self, status, body, content_type):
            """Send initial role/text SSE events, then resume the source after the reader catches it."""
            if not hold_stream or not content_type.startswith("text/event-stream"):
                return super()._reply(status, body, content_type)
            first = body.find(b"\n\n") + 2
            split = body.find(b"\n\n", first) + 2
            try:
                self.send_response(status)
                self.send_header("Content-Type", content_type)
                self.send_header("Content-Length", str(len(body)))
                self.send_header("Cache-Control", "no-store")
                self.end_headers()
                self.wfile.write(body[:split]); self.wfile.flush()
                released = self.journal.tts_seen.wait(15)
                self.journal.record({"kind": "stream-wait-for-speak", "released_by_synthesis": released})
                if not released:
                    return False
                self.wfile.write(body[split:]); self.wfile.flush()
                return True
            except OSError:
                return False

    def configure(journal, audio_bytes):
        """Bind one run's in-memory audio and metadata-only journal."""
        return type("LiveSpeakHandler", (Handler,), {"journal": journal, "audio_bytes": audio_bytes})

    def settings_payload(port):
        """Seed speed1.01 solely in the temporary fixture so its persistent label and meaning can be checked."""
        settings = json.loads(original_settings(port))
        settings["audioProviders"][0]["speed"] = 1.01
        return json.dumps(settings, sort_keys=True).encode()

    def driver_json(driver, *arguments, **kwargs):
        """Retain explicit native assertions in the final evidence packet."""
        try:
            result = original_driver(driver, *arguments, **kwargs)
        except module.SmokeError:
            if len(arguments) >= 2:
                diagnostic = original_driver(driver, "diagnose", arguments[1], timeout=10)
                (EVIDENCE / "native-failure-controls.json").write_text(json.dumps(diagnostic, indent=2) + "\n")
            raise
        if arguments and arguments[0] == "play":
            for key in ("context_speak_during_generation", "settings_kept_speaking", "settings_audio_stop_used"):
                assert result.get(key) is True
                observed[key] = True
        if arguments and arguments[0] == "settings":
            assert result.get("numeric_audio_fields_checked") is True
            observed["numeric_audio_fields_checked"] = True
        return result

    def execute_run(*args, **kwargs):
        """Require source generation to have waited for speech and preserve normal Quit/privacy results."""
        result = original_execute(*args, **kwargs)
        records = [json.loads(line) for line in (args[-1] / "mock-journal.jsonl").read_text().splitlines()]
        assert any(r.get("kind") == "stream-wait-for-speak" and r.get("released_by_synthesis") is True for r in records)
        result["actions"].update(observed)
        result["mock"]["source_released_by_speech"] = True
        return result

    source = (ROOT / "scripts/audio-smoke-driver.swift").read_text()
    source = source.replace('if role == kAXButtonRole || role == kAXCheckBoxRole {',
        'if role == kAXButtonRole || role == kAXCheckBoxRole || role == kAXTextFieldRole || role == kAXStaticTextRole {').replace(
        '"id": identifier(element) ?? ""', '"id": identifier(element) ?? "", "value": stringAttribute(element, kAXValueAttribute) ?? ""')
    source = source.replace('        try press(speaker, stage: "speak")', '''        let (_, point) = try answerContextTarget(pid: pid)
        click(at: point, button: .right, count: 1)
        guard let menuSpeak = waitForElement(in: app, seconds: 3, predicate: {
            stringAttribute($0, kAXRoleAttribute) == kAXMenuItemRole && title($0) == "Speak"
        }) else { throw DriverFailure.action("live-context-speak-menu") }
        try press(menuSpeak, stage: "live-context-speak")''', 1)
    old = '''        guard let stop = findElement(in: app, identifier: "audio-stop-button") else { throw DriverFailure.stopButton }
        try press(stop, stage: "stop-playback")'''
    new = '''        guard let settings = findElement(in: app, identifier: "sidebar-settings") else { throw DriverFailure.settingsList }
        try press(settings, stage: "settings-during-speech")
        guard let status = waitForElement(in: app, seconds: 3, predicate: { identifier($0) == "settings-audio-status" }),
              (stringAttribute(status, kAXValueAttribute) ?? title(status) ?? "").contains("Speaking"),
              let stop = findElement(in: app, identifier: "settings-stop-audio") else {
            throw DriverFailure.action("settings-keeps-speaking")
        }
        try press(stop, stage: "settings-stop-playback")
        guard let cancel = findElement(in: app, predicate: { stringAttribute($0, kAXRoleAttribute) == kAXButtonRole && title($0) == "Cancel" }) else {
            throw DriverFailure.settingsCancel
        }
        try press(cancel, stage: "return-after-settings-speech")
        guard let chat = waitForElement(in: app, seconds: 3, predicate: {
            identifier($0)?.hasPrefix("chat-open-button-") == true || title($0)?.hasPrefix("Open chat:") == true
        }) else { throw DriverFailure.action("return-to-synthetic-chat") }
        try press(chat, stage: "reopen-synthetic-chat")''' 
    assert old in source
    source = source.replace(old, new, 1).replace('"speaker_pressed": true,\n            "speaker_answer_count": speakerCount,',
        '"speaker_pressed": true, "context_speak_during_generation": true, "settings_kept_speaking": true, "settings_audio_stop_used": true,\n            "speaker_answer_count": speakerCount,', 1)
    marker = '        guard let addTTS = waitForElement(in: app, seconds: 5, predicate: { element in'
    checks = '''        guard let row = findElement(in: app, identifier: "settings-audio-provider-B5274B40-E0C8-41A4-B6A4-E8A0480271E1"),
              let position = copyAttribute(row, kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID() else {
            throw DriverFailure.action("numeric-tts-row")
        }
        var point = CGPoint.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point) else { throw DriverFailure.action("numeric-tts-point") }
        click(at: CGPoint(x: point.x + 15, y: point.y + 12), button: .left, count: 1)
        guard waitForElement(in: app, seconds: 3, predicate: {
            stringAttribute($0, kAXRoleAttribute) == kAXTextFieldRole &&
                stringAttribute($0, kAXValueAttribute) == "1"
        }) != nil else { throw DriverFailure.action("numeric-sentence-value") }
        guard findElement(in: app, predicate: {
            stringAttribute($0, kAXRoleAttribute) == kAXTextFieldRole &&
                stringAttribute($0, kAXValueAttribute) == "1.01"
        }) != nil else { throw DriverFailure.action("numeric-speed-value") }
        guard findElement(in: app, predicate: {
            (stringAttribute($0, kAXValueAttribute) ?? title($0) ?? "").contains("1% faster")
        }) != nil else { throw DriverFailure.action("numeric-speed-explanation") }

'''
    assert source.count(marker) == 1
    source = source.replace(marker, checks + marker).replace('"settings_saved": false', '"settings_saved": false, "numeric_audio_fields_checked": true')
    module.configure_handler = configure
    module.settings_payload = settings_payload
    module.driver_json = driver_json
    module.execute_run = execute_run
    module.EVIDENCE_ROOT = EVIDENCE / "gui"
    with tempfile.TemporaryDirectory(prefix="forgetfulchat-live-speak-driver-source-") as temporary:
        driver = Path(temporary) / "live-speak-driver.swift"
        driver.write_text(source)
        module.DRIVER_SOURCE = driver
        return module.main()


if __name__ == "__main__":
    raise SystemExit(main())
