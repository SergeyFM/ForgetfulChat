# Chat voice selector and button help — 2026-11-24

User-authorized direct Codex follow-up, candidate `0.2.3-uat.20261124.3`,
macOS26.7.1 (25G241) arm64. Existing private settings were not read or changed.

A Voice picker appears next to Dictate/Voice Mode only when the effective TTS
profile has saved discovered voices. Default retains the saved/manual voice;
selecting a discovered voice creates a RAM-only override scoped to chat/provider.
Future explicit speech and Voice Mode starts use it; active audio keeps captured
settings. Provider switches retain local choices, stale removed voices fall back,
and deleting the chat/ending session clears them. No automatic discovery/preview.
Speech buttons expose short native help matching their current action; missing
chat action/attachment hover names were added.

Release build exit0; focused18 tests/2 suites exit0; full495 tests/73 isolated runs
exit0. The new regression verifies saved default, exact selected profile, unchanged
Settings, other-chat/provider isolation, invalid choice rejection, provider switch
restoration, captured-value stability, reset to default, stale discovery fallback
and chat/session cleanup. Harness compilation/mock-route validation exit0.

Package generation exit0. Fresh extraction passed strict/deep signature check,
both executable modes0755, CLI help, ZIP CRC and all12 payload hashes. Immutable
hashes in [package.json](package.json); command results in [checks.json](checks.json).

Native synthetic verification passed on the exact package (exit0). Focused evidence
does not close historical full privacy/UI/IME/physical microphone/minimum OS/Intel/
quarantine/notarization or subjective real-provider listening gates. Local ad-hoc
candidate only. No new physical capture or clipboard mutation is required.


## Native GUI and privacy evidence

[GUI run](gui/run-20261124T152040Z-55653/run.json) and [trace run](privacy/run-20261124T152005Z-55648-01/run.json)
used the active console account, exact packaged executable hash and PID55704.
Accessibility and keyboard posting were available; existing microphone permission
was not requested or used. Automation submitted synthetic text, confirmed saved
M1 initially, selected F1 in the chat picker and checked exact F1 in two subsequent
TTS requests. AX help was exactly Dictate/Voice Mode. Playback/Stop, held synthesis
cancellation/late-response rejection, selection menus, draft add/copy/Cancel and
normal Quit passed. No clipboard mutation or physical capture.

The process-attributed trace retained3938 rows and started before launch.
Synthetic settings unchanged at mode0600; zero new files/bytes and zero canary
hits. No audio files staged, mock port closed, app normally exited, temporary home
removed and tracer stopped. This is focused evidence, not full privacy acceptance
or proof of OS/provider erasure. No implementation work remains for this request.
