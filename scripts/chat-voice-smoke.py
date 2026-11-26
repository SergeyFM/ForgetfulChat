#!/usr/bin/env python3
"""Verify chat-local discovered voice selection and short speech-button help using synthetic native fixtures."""
import importlib.util
import json
from pathlib import Path
import sys
import tempfile

ROOT = Path(__file__).resolve().parent.parent
EVIDENCE = ROOT / "docs/development/evidence/chat-voice-20261124"


def load(name, filename):
    """Load the existing bounded GUI or trace harness without running its main entry point."""
    spec = importlib.util.spec_from_file_location(name, ROOT / "scripts" / filename)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def main():
    """Reuse synthetic lifecycle/privacy checks and require a changed voice on actual speech requests."""
    if "--trace" in sys.argv:
        sys.argv.remove("--trace")
        trace = load("chat_voice_trace", "audio-trace.py")
        trace.SMOKE_SCRIPT = Path(__file__).resolve()
        trace.SMOKE_EVIDENCE_ROOT = EVIDENCE / "gui"
        trace.EVIDENCE_ROOT = EVIDENCE / "privacy"
        return trace.main()
    module = load("chat_voice_audio", "audio-smoke.py")
    original_settings = module.settings_payload
    original_driver = module.driver_json
    original_execute = module.execute_run
    observed = {}

    def settings_payload(port):
        """Seed a non-default discovered choice so request validation proves the chat override is used."""
        settings = json.loads(original_settings(port))
        settings["audioProviders"][0]["voice"] = "M1"
        settings["audioProviders"][0]["availableVoices"] = ["M1", "F1"]
        return json.dumps(settings, sort_keys=True).encode()

    def driver_json(driver, *arguments, **kwargs):
        """Keep native selection and help assertions visible in the final evidence record."""
        result = original_driver(driver, *arguments, **kwargs)
        if arguments and arguments[0] == "play":
            for key in ("chat_voice_changed", "speech_button_help_checked"):
                assert result.get(key) is True
                observed[key] = True
        return result

    def execute_run(*args, **kwargs):
        """Preserve exact request, unchanged-settings and normal-Quit checks from the shared harness."""
        result = original_execute(*args, **kwargs)
        result["actions"].update(observed)
        return result

    source = (ROOT / "scripts/audio-smoke-driver.swift").read_text()
    marker = '        try press(speaker, stage: "speak")'
    checks = '''        guard let picker = findElement(in: app, identifier: "audio-chat-voice-picker"),
              (stringAttribute(picker, kAXValueAttribute) ?? "").contains("M1") else {
            throw DriverFailure.action("chat-voice-default")
        }
        for (id, expected) in [("audio-dictate-button", "Dictate"), ("audio-voice-mode-button", "Voice Mode")] {
            guard let button = findElement(in: app, identifier: id),
                  stringAttribute(button, kAXHelpAttribute) == expected else {
                throw DriverFailure.action("speech-button-help")
            }
        }
        try press(picker, stage: "open-chat-voices")
        guard let voice = waitForElement(in: app, seconds: 3, predicate: {
            stringAttribute($0, kAXRoleAttribute) == kAXMenuItemRole && title($0) == "F1"
        }) else { throw DriverFailure.action("chat-voice-choice") }
        try press(voice, stage: "select-chat-voice")
        guard waitForPredicate(in: app, seconds: 3, predicate: {
            guard let updated = findElement(in: app, identifier: "audio-chat-voice-picker") else { return false }
            return (stringAttribute(updated, kAXValueAttribute) ?? "").contains("F1")
        }) else { throw DriverFailure.action("chat-voice-selected") }
'''
    assert source.count(marker) == 1
    source = source.replace(marker, checks + marker).replace('"speaker_pressed": true,\n            "speaker_answer_count": speakerCount,',
        '"speaker_pressed": true, "chat_voice_changed": true, "speech_button_help_checked": true,\n            "speaker_answer_count": speakerCount,', 1)
    module.settings_payload = settings_payload
    module.driver_json = driver_json
    module.execute_run = execute_run
    module.EVIDENCE_ROOT = EVIDENCE / "gui"
    with tempfile.TemporaryDirectory(prefix="forgetfulchat-chat-voice-source-") as temporary:
        driver = Path(temporary) / "chat-voice-driver.swift"
        driver.write_text(source)
        module.DRIVER_SOURCE = driver
        return module.main()


if __name__ == "__main__":
    raise SystemExit(main())
