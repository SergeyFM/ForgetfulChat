#!/usr/bin/env python3
"""Verify reply pause/resume/stop, icon help and draft-only Settings Clear using synthetic native fixtures."""
import importlib.util
import json
from pathlib import Path
import sys
import tempfile

ROOT = Path(__file__).resolve().parent.parent
EVIDENCE = ROOT / "docs/development/evidence/speech-actions-20261125"


def load(name, filename):
    """Load the existing bounded GUI or trace harness without running its main entry point."""
    spec = importlib.util.spec_from_file_location(name, ROOT / "scripts" / filename)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def main():
    """Reuse bounded synthetic lifecycle/privacy checks while exercising reply speech controls and Clear/Cancel."""
    if "--trace" in sys.argv:
        sys.argv.remove("--trace")
        trace = load("speech_actions_trace", "audio-trace.py")
        trace.SMOKE_SCRIPT = Path(__file__).resolve()
        trace.SMOKE_EVIDENCE_ROOT = EVIDENCE / "gui"
        trace.EVIDENCE_ROOT = EVIDENCE / "privacy"
        return trace.main()
    module = load("speech_actions_audio", "audio-smoke.py")
    original_driver = module.driver_json
    original_execute = module.execute_run
    observed = {}

    class Handler(module.AudioMockHandler):
        """Supply one exact speech chunk so the separate held-request test is not consumed by lookahead."""
        def _reply(self, status, body, content_type):
            """Keep source role/text/terminal SSE events; omit unrelated code/table blocks from this pause fixture."""
            if content_type.startswith("text/event-stream"):
                events = body.split(b"\n\n")
                body = b"\n\n".join(events[:2] + events[-3:])
            return super()._reply(status, body, content_type)

    def configure(journal, audio_bytes):
        """Bind one run's synthetic WAV and metadata-only journal to its isolated handler."""
        return type("SpeechActionsHandler", (Handler,), {"journal": journal, "audio_bytes": audio_bytes})

    def driver_json(driver, *arguments, **kwargs):
        """Keep native pause/resume, Stop, help and draft-clear assertions visible in the final evidence record."""
        result = original_driver(driver, *arguments, **kwargs)
        if arguments and arguments[0] == "play":
            for key in ("reply_pause_resume_checked", "reply_stop_checked", "reply_button_help_checked"):
                assert result.get(key) is True
                observed[key] = True
        if arguments and arguments[0] == "settings":
            assert result.get("clear_draft_cancel_checked") is True
            observed["clear_draft_cancel_checked"] = True
        return result

    def execute_run(*args, **kwargs):
        """Preserve exact request, unchanged-settings and normal-Quit checks from the shared harness."""
        result = original_execute(*args, **kwargs)
        result["actions"].update(observed)
        return result

    source = (ROOT / "scripts/audio-smoke-driver.swift").read_text()
    marker = '        guard let stop = findElement(in: app, identifier: "audio-stop-button") else { throw DriverFailure.stopButton }'
    checks = '''        guard let pause = findElement(in: app, predicate: {
            identifier($0)?.hasPrefix("audio-pause-message-") == true
        }), stringAttribute(pause, kAXHelpAttribute) == "Pause Speech" else {
            throw DriverFailure.action("reply-pause-button")
        }
        try press(pause, stage: "pause-reply")
        guard waitForStatus(app, seconds: 3, matching: "paused") else { throw DriverFailure.action("reply-paused") }
        // The fixture is eight seconds; pause beyond its original ten-second watchdog.
        Thread.sleep(forTimeInterval: 11.5)
        guard currentStatus(app).localizedCaseInsensitiveContains("paused") else {
            throw DriverFailure.action("pause-outlives-watchdog")
        }
        guard let resume = findElement(in: app, predicate: {
            identifier($0)?.hasPrefix("audio-pause-message-") == true
        }), stringAttribute(resume, kAXHelpAttribute) == "Resume Speech" else {
            throw DriverFailure.action("reply-resume-button")
        }
        try press(resume, stage: "resume-reply")
        guard waitForStatus(app, seconds: 3, matching: "speaking") else { throw DriverFailure.action("reply-resumed") }
        guard let stop = findElement(in: app, predicate: {
            identifier($0)?.hasPrefix("audio-stop-message-") == true
        }), stringAttribute(stop, kAXHelpAttribute) == "Stop Speech" else {
            throw DriverFailure.action("reply-stop-button")
        }
        guard let delete = findElement(in: app, predicate: { identifier($0)?.hasPrefix("delete-message-") == true }),
              stringAttribute(delete, kAXHelpAttribute) == "Delete Message" else {
            throw DriverFailure.action("message-delete-help")
        }'''
    assert source.count(marker) == 1
    source = source.replace(marker, checks).replace('"speaker_pressed": true,\n            "speaker_answer_count": speakerCount,',
        '"speaker_pressed": true, "reply_pause_resume_checked": true, "reply_stop_checked": true, "reply_button_help_checked": true,\n            "speaker_answer_count": speakerCount,', 1)
    marker = '        guard let addTTS = waitForElement(in: app, seconds: 5, predicate: { element in'
    checks = '''        guard let clear = findElement(in: app, identifier: "settings-clear") else {
            throw DriverFailure.action("settings-clear-button")
        }
        try press(clear, stage: "clear-settings-draft")
        guard waitForPredicate(in: app, seconds: 3, predicate: {
            matchingIdentifiers(in: app, prefix: "settings-audio-provider-").isEmpty &&
                !matchingIdentifiers(in: app, prefix: "settings-provider-").contains { UUID(uuidString: String($0.dropFirst("settings-provider-".count))) != nil }
        }) else { throw DriverFailure.action("settings-clear-draft") }
        guard let discard = findElement(in: app, predicate: {
            stringAttribute($0, kAXRoleAttribute) == kAXButtonRole && title($0) == "Cancel"
        }) else { throw DriverFailure.settingsCancel }
        try press(discard, stage: "cancel-cleared-draft")
        guard let reopen = findElement(in: app, identifier: "sidebar-settings") else { throw DriverFailure.settingsList }
        try press(reopen, stage: "reopen-original-settings")
        guard waitForElement(in: app, seconds: 3, predicate: {
            identifier($0) == "settings-audio-provider-B5274B40-E0C8-41A4-B6A4-E8A0480271E1"
        }) != nil else { throw DriverFailure.action("clear-cancel-restores-provider") }
'''
    assert source.count(marker) == 1
    source = source.replace(marker, checks + marker).replace('"settings_saved": false',
        '"settings_saved": false, "clear_draft_cancel_checked": true')
    module.configure_handler = configure
    module.driver_json = driver_json
    module.execute_run = execute_run
    module.EVIDENCE_ROOT = EVIDENCE / "gui"
    with tempfile.TemporaryDirectory(prefix="forgetfulchat-speech-actions-source-") as temporary:
        driver = Path(temporary) / "speech-actions-driver.swift"
        driver.write_text(source)
        module.DRIVER_SOURCE = driver
        return module.main()


if __name__ == "__main__":
    raise SystemExit(main())
