# 0.2.1 — Transcript and Voice Mode validation

Released locally on 2026-11-22 on macOS 26.7.1 (25G241), arm64, Swift 6.4;
SDK 26.5 is selected by the project wrapper. The 0.2.0 package is preserved.

The release fixes stable streaming Markdown/wrapping and display-only trailing
whitespace; one footer speaker; selected-text Speak and whole-answer menus;
outside-click deselection; Delete for every request/answer; compact audio
controls and a per-chat session-only Speak thoughts checkbox, default off.
Voice Mode admits spoken/typed turns through stable FIFO receipts while model
work continues, emits completed sentences before final completion, and chunks
long speech with bounded playback subdivision. Capture pauses for playback and
silent preemption skips STT. Audio Stop leaves admitted chat requests running.

Verification:

- Full `sh scripts/test-core.sh`: exit 0,474 tests / 69 isolated runs. Final focused
  audio 14 / 1 and transcript/selection 17 / 3 pass. These include early sentence
  playback while the answer feed is pending, silence preemption, long Unicode
  chunk ordering, voice queue draft preservation, and thought/selection policy.
  [Full log](integration/complete-core.log), [audio](integration/audio-option-final.log),
  [selection](integration/selection-final.log).
- `sh scripts/build.sh -c release`: exit 0.
  [Final build](integration/release-build-latest.log).
- Packaged audio GUI passes on PID 26596, normal Quit: one speaker, two Delete
  controls, provider selectors, thought toggle default/roundtrip, actual WAV
  playback/Stop, whole-answer context speech, both context menus and outside-click
  deselection. Held synthesis released after Stop causes no late playback.
  Settings Add/Copy/Cancel preserves the synthetic settings file.
  [GUI receipt](gui/run-20261122T161914Z-26566/run.json).
- The monitored temporary home has zero new files/canary hits and no audio
  staging; settings remain 0600 and unchanged. The process-filtered trace records
  3,920 attributed rows. [Trace receipt](privacy/run-20261122T161838Z-26561-01/run.json).
  This is scoped evidence, not full R-12 acceptance.
- Final-build native wheel GUI passes three queued responses/117 SSE chunks:
  upward scrolling stays paused while content grows, momentum alone cannot
  rearm, Jump reaches bottom, deliberate downward scrolling reaches bottom and
  settles at scrollbar ratio 1 without drift. Normal Quit and temporary-home
  cleanup pass. [Scroll receipt](scroll/run-20261122T162043Z-26631/run.json).
- Final ZIP CRC, 10 payload hashes, original/fresh signatures and 0755 executable
  pass. Every final app payload byte equals the fresh-extracted app used in both
  passing GUI runs. [Release validation](integration/final-release-validation.json).
  Archive SHA-256: `7aaee3c2bc45c83f16d005ecb54a7896621dfcfd741e4b2386729b6a850a4f66`.
- Three changed diagrams were rendered/reviewed; final synthetic screenshots
  confirm wrapping, footer and compact controls. Documentation consistency and
  `git diff --check` pass. Final whitespace cleanup has no behavioral change.

Earlier failures are retained. Review/GUI checks found and repaired queue draft
clearing, microphone startup/preemption races, action-row AX identifier masking
and selection ownership timing. Harness repairs cover Python 3.9 `lstat`, fresh AX
checkbox values, genuine double-click sequencing, viewport targeting and HID
Escape for the menu tracking loop. A stale owner was replaced by a weak output
view registry installed before interaction; no selection content is retained.

Artifacts: `release/0.2.1/ForgetfulChat.app` and
`release/0.2.1/ForgetfulChat-0.2.1-arm64.zip`.
The package is ad-hoc signed and not notarized. Physical microphone conversation,
full privacy/UI/IME, macOS 14, Intel and quarantined-download acceptance remain
open. A controlled synthetic microphone input/operator is still needed; the GUI
runs deliberately never start physical capture or alter the clipboard. Real
settings and services were not changed. Model usage is unavailable from the
native collaboration runtime; no usage totals were invented.
