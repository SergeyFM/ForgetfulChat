#!/usr/bin/env python3
"""Verify new speech/thinking controls in the exact packaged app with synthetic data and an optional process trace."""
import importlib.util
import json
from pathlib import Path
import sys
import tempfile

ROOT = Path(__file__).resolve().parent.parent
EVIDENCE = ROOT / "docs/development/evidence/voice-thinking-20261128"


def load(name, filename):
    """Load the existing bounded harness without executing its command-line entry point."""
    spec = importlib.util.spec_from_file_location(name, ROOT / "scripts" / filename)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def main():
    """Keep microphone/clipboard untouched while checking native pause, settings and supported-level menus."""
    if "--trace" in sys.argv:
        sys.argv.remove("--trace")
        trace = load("voice_thinking_trace", "audio-trace.py")
        trace.SMOKE_SCRIPT = Path(__file__).resolve()
        trace.SMOKE_EVIDENCE_ROOT = EVIDENCE / "gui"
        trace.EVIDENCE_ROOT = EVIDENCE / "privacy"
        return trace.main()
    module = load("voice_thinking_audio", "audio-smoke.py")
    module.CHAT_CANARY = "Show the new speech and thinking controls."
    module.TTS_BLOCK_TEXT = "Pause, resume or stop reading with the controls below."
    original_payload = module.settings_payload
    original_driver = module.driver_json
    original_execute = module.execute_run
    observed = {}

    def settings_payload(port):
        """Declare synthetic effort support and default Off without any private provider configuration."""
        settings = json.loads(original_payload(port))
        settings["providers"][0]["parameters"]["temperature"] = 1
        settings["providers"][0]["parameters"]["thinking"] = {
            "format": "reasoningEffort", "levels": ["off", "low", "medium", "high"], "level": "off"
        }
        return (json.dumps(settings, indent=2, sort_keys=True) + "\n").encode()

    class Handler(module.AudioMockHandler):
        """Inspect only synthetic wire booleans and keep one answer chunk for bounded pause checks."""
        def _chat(self, body):
            """Record parameter-match booleans without logging request bodies or provider details."""
            request = json.loads(body)
            self.journal.record({"kind": "thinking-wire", "off_is_none": request.get("reasoning_effort") == "none",
                                 "temperature_is_one": request.get("temperature") == 1})
            return super()._chat(body)

        def _reply(self, status, body, content_type):
            """Avoid consuming the separate held-response test through speech lookahead."""
            if content_type.startswith("text/event-stream"):
                events = body.split(b"\n\n")
                body = b"\n\n".join(events[:2] + events[-3:])
            return super()._reply(status, body, content_type)

    def configure(journal, audio_bytes):
        """Bind this run's synthetic audio and metadata journal to its loopback handler."""
        return type("VoiceThinkingHandler", (Handler,), {"journal": journal, "audio_bytes": audio_bytes})

    def driver_json(driver, *arguments, **kwargs):
        """Require new native assertions and capture an owned-window screenshot outside the temporary app home."""
        result = original_driver(driver, *arguments, **kwargs)
        if arguments and arguments[0] == "play":
            for key in ("toolbar_pause_resume_checked", "thinking_menu_checked", "owned_screenshot_written"):
                assert result.get(key) is True
                observed[key] = True
        if arguments and arguments[0] == "settings":
            assert result.get("silence_delay_visible") is True
            observed["silence_delay_visible"] = True
        return result

    def execute_run(*args, **kwargs):
        """Preserve normal Quit and unchanged synthetic-settings/privacy assertions from the shared harness."""
        result = original_execute(*args, **kwargs)
        events = [json.loads(line) for line in (args[-1] / "mock-journal.jsonl").read_text().splitlines()]
        wire = [event for event in events if event.get("kind") == "thinking-wire"]
        assert len(wire) == 1 and wire[0]["off_is_none"] and wire[0]["temperature_is_one"]
        result["actions"].update(observed)
        result["mock"]["thinking_off_and_temperature_verified"] = True
        return result

    source = (ROOT / "scripts/audio-smoke-driver.swift").read_text().replace("Synthetic audio smoke marker paragraph.", module.TTS_BLOCK_TEXT)
    marker = '        guard let stop = findElement(in: app, identifier: "audio-stop-button") else { throw DriverFailure.stopButton }'
    checks = '''        guard let picker = findElement(in: app, identifier: "chat-thinking-picker"),
              (stringAttribute(picker, kAXValueAttribute) ?? "").contains("Off") else {
            throw DriverFailure.action("thinking-picker-off")
        }
        try press(picker, stage: "thinking-menu")
        for label in ["Default", "Off", "Low", "Medium", "High"] {
            guard waitForElement(in: app, seconds: 2, predicate: {
                stringAttribute($0, kAXRoleAttribute) == kAXMenuItemRole && title($0) == label
            }) != nil else { throw DriverFailure.action("thinking-supported-choices") }
        }
        try dismissMenu(pid: pid)
        guard let pause = findElement(in: app, identifier: "audio-pause-button"),
              stringAttribute(pause, kAXHelpAttribute) == "Pause Speech" else { throw DriverFailure.action("toolbar-pause-help") }
        try press(pause, stage: "toolbar-pause")
        guard waitForStatus(app, seconds: 3, matching: "paused") else { throw DriverFailure.action("toolbar-paused") }
        try saveOwnedWindow(pid: pid)
        Thread.sleep(forTimeInterval: 11.5)
        guard currentStatus(app).localizedCaseInsensitiveContains("paused"),
              let resume = findElement(in: app, identifier: "audio-pause-button"),
              stringAttribute(resume, kAXHelpAttribute) == "Resume Speech" else { throw DriverFailure.action("toolbar-resume-help") }
        try press(resume, stage: "toolbar-resume")
        guard waitForStatus(app, seconds: 3, matching: "speaking") else { throw DriverFailure.action("toolbar-resumed") }
'''
    assert source.count(marker) == 1
    source = source.replace(marker, checks + marker).replace('"speaker_pressed": true,\n            "speaker_answer_count": speakerCount,',
        '"speaker_pressed": true, "toolbar_pause_resume_checked": true, "thinking_menu_checked": true, "owned_screenshot_written": true,\n            "speaker_answer_count": speakerCount,', 1)
    marker = '        guard let addTTS = waitForElement(in: app, seconds: 5, predicate: { element in'
    checks = '''        guard let row = findElement(in: app, identifier: "settings-audio-provider-C8082D54-1952-4A6C-A617-DADAF70916B4"),
              let position = copyAttribute(row, kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID() else {
            throw DriverFailure.action("stt-delay-row")
        }
        var point = CGPoint.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point) else { throw DriverFailure.action("stt-delay-point") }
        click(at: CGPoint(x: point.x + 15, y: point.y + 12), button: .left, count: 1)
        Thread.sleep(forTimeInterval: 0.5)
        try saveOwnedWindow(pid: pid, filename: "voice-settings-controls.png")
        guard waitForPredicate(in: app, seconds: 3, predicate: {
            findElement(in: app, identifier: "audio-silence-delay") != nil && findElement(in: app, predicate: {
                stringAttribute($0, kAXRoleAttribute) == kAXTextFieldRole && Double(stringAttribute($0, kAXValueAttribute) ?? "") == 2
            }) != nil
        }) else { throw DriverFailure.action("silence-delay-default") }
'''
    assert source.count(marker) == 1
    source = source.replace(marker, checks + marker).replace('"settings_saved": false', '"settings_saved": false, "silence_delay_visible": true')
    # Capture only the owned synthetic app window; no desktop or other application pixels enter the guide.
    screenshot = json.dumps(str(ROOT / "img"))
    helper = '''    /// Writes only this synthetic application's visible window for the additive user-guide illustration.
    private static func saveOwnedWindow(pid: Int32, filename: String = "voice-thinking-controls.png") throws {
        Thread.sleep(forTimeInterval: 0.6)
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        guard let owned = windows.first(where: { ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid && ($0[kCGWindowLayer as String] as? NSNumber)?.intValue == 0 }),
              let number = owned[kCGWindowNumber as String] as? NSNumber else { throw DriverFailure.action("screenshot-owned-window") }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-l", number.stringValue, SCREENSHOT_PATH + "/" + filename]
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw DriverFailure.action("screenshot-write") }
    }

'''.replace("SCREENSHOT_PATH", screenshot)
    source = source.replace('    /// Dispatches one documented harness action', helper + '    /// Dispatches one documented harness action', 1)
    module.settings_payload = settings_payload
    module.configure_handler = configure
    module.driver_json = driver_json
    module.execute_run = execute_run
    module.EVIDENCE_ROOT = EVIDENCE / "gui"
    with tempfile.TemporaryDirectory(prefix="forgetfulchat-voice-thinking-driver-") as temporary:
        path = Path(temporary) / "voice-thinking-driver.swift"
        path.write_text(source)
        module.DRIVER_SOURCE = path
        return module.main()


if __name__ == "__main__":
    raise SystemExit(main())
