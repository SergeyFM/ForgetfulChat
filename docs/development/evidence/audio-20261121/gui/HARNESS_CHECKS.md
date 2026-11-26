# Audio GUI smoke harness preparation

Date: 2026-11-21  
Host: macOS 26.7.1 (25G241), arm64.  
SDK selected by the repository helper: macOS 26.5 because the selected macOS 27 SDK is missing the required SwiftUI macro plugin from the installed Command Line Tools.

## Checks completed

- `python3 -m py_compile scripts/audio-smoke.py` — exit 0; see [python-syntax-final.log](python-syntax-final.log).
- `python3 scripts/audio-smoke.py --help` — exit 0; see [python-help-final.log](python-help-final.log).
- `python3 scripts/audio-smoke.py --validate-harness` — exit 0. It compiled the native driver into a temporary directory and did not launch a GUI; see [driver-helper-compile.log](driver-helper-compile.log).
- `python3 scripts/audio-smoke.py --preflight-only` — exit 0. Active-console account match, AX trust, and key-event posting are true; microphone access was already authorized, and no permission request was made. See [preflight.log](preflight.log).
- `python3 scripts/check_docs.py` — exit 0; see [docs-check.log](docs-check.log).
- `sh scripts/test-core.sh --filter AudioProviderTests` — exit 0, 10 tests passed; see [focused-tests-provider-cancel-fix.log](../core/focused-tests-provider-cancel-fix.log).
- `sh scripts/test-core.sh --filter AudioSettingsTests` — exit 0, 2 tests passed; see [focused-tests-settings-final.log](../core/focused-tests-settings-final.log).
- `sh scripts/test-core.sh --filter AudioControllerTests` — exit 0, 11 tests passed, including native PCM/WAV, capture endpoint and audio-only Stop cases; see [audio-controller-tests-uuid-stop.log](../core/audio-controller-tests-uuid-stop.log).

Earlier failed focused build attempts remain in the core evidence directory with their actual exits. The cancellation failure in the pre-fix run is preserved in [focused-tests-provider-stable.log](../core/focused-tests-provider-stable.log).

## GUI run status

The app has not been launched. The GUI run remains gated on the coordinator's release-bundle and desktop clearance. The CLI requires `--bundle` with the absolute path of the exact app bundle and verifies bundle identifier `fm.sergey.ForgetfulChat` before launch. Its isolated settings use only synthetic loopback profiles and explicit chat, TTS and STT defaults. The prepared flow plays one synthetic WAV and stops during playback, then issues a second TTS request whose response stays gated until the UI reports Stop during “Generating speech”; it releases that response afterward and samples status for 8.5 seconds to detect late playback. The same run adds and copies a synthetic audio Settings draft and cancels without saving.

No microphone permission was requested, no audio was recorded, no clipboard was changed, and no temporary app home or mock server was created during these checks. The read-only console and automation preflight passed; GUI launch and process-filtered `fs_usage` tracing remain gated on the coordinator's release-bundle and desktop clearance. The trace wrapper is `scripts/audio-trace.py`.
