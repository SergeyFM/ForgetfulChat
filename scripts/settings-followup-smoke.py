#!/usr/bin/env python3
"""Reuse the synthetic audio GUI harness with focused settings-control checks and separate evidence."""
import importlib.util
from pathlib import Path
import sys
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent


def main() -> int:
    """Compile an isolated extended native driver, then run the existing bounded console/privacy harness."""
    spec = importlib.util.spec_from_file_location("audio_smoke", ROOT / "scripts/audio-smoke.py")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    source = (ROOT / "scripts/audio-smoke-driver.swift").read_text()
    marker = '        guard let addTTS = waitForElement(in: app, seconds: 5, predicate: { element in'
    assert source.count(marker) == 1
    checks = '''        guard findElement(in: app, identifier: "settings-import") != nil,
              findElement(in: app, identifier: "settings-export") != nil else {
            throw DriverFailure.action("settings-transfer-controls")
        }
        guard let appearance = findElement(in: app, predicate: { title($0) == "Appearance & Behavior" }) else {
            throw DriverFailure.action("appearance-section")
        }
        try press(appearance, stage: "open-appearance")
        guard let beep = waitForElement(in: app, seconds: 5, predicate: { identifier($0) == "settings-completion-beep" }),
              let seconds = findElement(in: app, identifier: "settings-completion-beep-seconds"),
              (copyAttribute(beep, kAXValueAttribute) as? NSNumber)?.intValue == 1,
              stringAttribute(seconds, kAXValueAttribute) == "60" else {
            throw DriverFailure.action("sound-default-controls")
        }
        try press(beep, stage: "disable-completion-beep")
        guard AXUIElementSetAttributeValue(seconds, kAXValueAttribute as CFString, "90" as CFString) == .success,
              (copyAttribute(beep, kAXValueAttribute) as? NSNumber)?.intValue == 0 else {
            throw DriverFailure.action("sound-draft-edit")
        }
        guard let providers = findElement(in: app, predicate: { title($0) == "Providers" }) else {
            throw DriverFailure.action("providers-section")
        }
        try press(providers, stage: "return-providers")
        emit(["event": "SETTINGS_FOLLOWUP_UI", "import_export_visible": true,
              "sound_default_enabled": true, "sound_default_seconds": 60,
              "sound_draft_disabled": true, "sound_draft_seconds": 90])
'''
    source = source.replace('"settings_saved": false',
        '"settings_saved": false, "import_export_visible": true, "sound_defaults_checked": true, "sound_draft_edited": true')
    original_driver_json = module.driver_json
    original_execute_run = module.execute_run
    observed = {}

    def driver_json(driver, *arguments, **kwargs):
        """Retain the new native assertions and prove CLI imports refuse a running GUI before touching files."""
        result = original_driver_json(driver, *arguments, **kwargs)
        if arguments and arguments[0] == "settings":
            for key in ("import_export_visible", "sound_defaults_checked", "sound_draft_edited"):
                assert result.get(key) is True
                observed[key] = True
            bundle_index = sys.argv.index("--bundle") + 1
            cli = Path(sys.argv[bundle_index]) / "Contents/MacOS/ForgetfulChatConfig"
            with tempfile.TemporaryDirectory(prefix="forgetfulchat-running-import-") as scratch:
                check = subprocess.run([str(cli), "--config-dir", scratch, "import", str(Path(scratch) / "absent.json")],
                    capture_output=True, timeout=10)
                assert check.returncode == 1 and b"Quit ForgetfulChat" in check.stderr
                assert not (Path(scratch) / "config.json").exists()
            observed["cli_import_refused_while_gui_running"] = True
        return result

    def execute_run(*args, **kwargs):
        """Attach the focused metadata booleans to the existing sanitized GUI/privacy evidence packet."""
        result = original_execute_run(*args, **kwargs)
        result["actions"].update(observed)
        return result

    module.driver_json = driver_json
    module.execute_run = execute_run
    with tempfile.TemporaryDirectory(prefix="forgetfulchat-settings-driver-source-") as directory:
        driver = Path(directory) / "settings-driver.swift"
        driver.write_text(source.replace(marker, checks + marker))
        module.DRIVER_SOURCE = driver
        module.EVIDENCE_ROOT = ROOT / "docs/development/evidence/settings-followup-20261124/gui"
        return module.main()


if __name__ == "__main__":
    raise SystemExit(main())
