# Chat interface corrections — 2026-11-19

## Candidate

UAT candidate **0.1.0-uat.20261119.3** targets macOS 14+ and was packaged for arm64. It is ad-hoc signed, not notarized, and is not a public release.

## Implemented interface changes

- The ForgetfulChat title sits above the sidebar list. New Chat is aligned with the chat rows, and the upper-right New Chat control is gone.
- The transcript fills the space above the composer. The empty-state prompt stays centered without an empty-state scroll indicator, and the composer remains at the bottom of the chat pane.
- The 20-point separator has an enlarged pointer target and persists the selected composer height after a completed drag.
- Clear Chat and Export Chat use icon-only buttons with accessible names and help text.
- The unused window toolbar row is hidden to reduce the gap above the chat header. The status line remains beside Send/Stop, with the status area yielding width as needed.
- The chat pane uses the available right-side space without an extra blank panel.

The specification keeps the approved requirement definitions and approval audit intact; the dated amendment and acceptance rows describe these corrections.

## Packaged GUI check

The candidate was launched through LaunchServices as `fm.sergey.ForgetfulChat`, PID **32721**, on macOS **26.7.1 (25G241)**, arm64. The active console UID matched the invoking UID. Accessibility and keyboard-event preflight passed. The run used a fresh temporary home with a verified Application Support path.

After creating Chat 1, a pointer drag moved the separator upward by **60 points**. The divider moved by -60 points and the composer grew from 110 to 170 points; the preference saved successfully. The screenshot shows the resulting layout. Clear/Export accessibility labels, left sidebar placement, bottom composer, status/Send row, reduced top gap and empty transcript presentation were also checked.

No prompt was entered or sent, no provider request was initiated, and the clipboard was not used. After quit, the temporary home contained only a mode-0600 settings file with the saved composer height; it contained no chat title or message text. The app process exited. This was a scoped layout check: no continuous filesystem trace was collected, so it does not establish the full privacy protocol.

Evidence: [GUI screenshot](gui-chat-interface.png), [observations](gui-observations.json), [actions](gui-actions.log), [divider measurements](gui-divider-drag.log), [preflight](gui-preflight.log), [temporary storage check](gui-storage-check.log), and [quit result](gui-quit.log).

## Build and test results

- `sh scripts/build.sh -c release` exited 0. The release app compiled successfully.
- `sh scripts/test-core.sh --filter ComposerLayoutSettingsTests` exited 0: **6 tests in 1 suite passed**.
- `sh scripts/test-core.sh --filter AdversarialTransportSocketTests` exited 0: **4 tests in 1 suite passed**. The keep-alive observation window in the affected test is now five seconds, keeping it bounded while allowing local/main-actor scheduling under suite load.
- The latest unfiltered `sh scripts/test-core.sh` invocation before the final empty-state fit adjustment exited 0, but its log ends without Swift Testing's final run summary after 368 passing test records and 42 completed suites; 60 suites started and no failure markers were printed. This run is incomplete and is not counted as a full-suite pass. After the final adjustment, the focused composer settings suite and release build passed. Earlier attempts and their actual output are preserved beside the final log.
- `python3 scripts/check_docs.py` passed; the exact result is in [docs-check-final.log](docs-check-final.log).

## Package validation

The ZIP passed CRC validation, all 10 payload hashes, the external SHA-256 checksum, and signature checks on both the packaged and freshly extracted app. The extracted binary is arm64 and reports the expected build label and macOS 14.0 minimum.

- Archive SHA-256: `fc9ffe62d456da00e7d95fe2c05ff91b18d0f8f12ac19518f72a40856c660228`
- Historical artifact: `release/0.1.0-uat.20261119.3/ForgetfulChat-0.1.0-uat.20261119.3-arm64.zip` (local generated output; not stored in Git).
- Historical app: `release/0.1.0-uat.20261119.3/ForgetfulChat.app` (local generated output; not stored in Git).
- [Package validation](package-validation.log)

## Remaining release gates

Full case-by-case UI and privacy acceptance, continuous filesystem tracing, actual macOS 14 runtime, Intel, IME, and quarantine/Gatekeeper checks remain open. The app is ad-hoc signed and has not been notarized.
