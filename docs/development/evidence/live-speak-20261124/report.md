# Live Speak and Settings continuity — 2026-11-24

User-authorized direct Codex follow-up. Candidate `0.2.3-uat.20261124.2`,
macOS26.7.1 (25G241), arm64. No private settings were read or changed.

## Implemented behavior

Whole-answer Speak while generating starts at the beginning of retained text,
reads complete sentences, waits when caught up and drains the completed remainder.
It captures the selected TTS profile and uses the existing bounded synthesis,
playback and memory admission. Stop, deleted messages and failed/stopped sources
invalidate the follower; stopping speech leaves chat generation running. Selected
text remains an exact snapshot; explicit thought speech retains its checkbox
independence. Opening Settings preserves active audio and displays its phase with
Stop Audio. Actual chat changes and session termination still stop it.

Sentences per speech request is now a numeric field (1–8). Speech speed has a
persistent label (0.25–4×) and explanation: 1.0 is normal; 1.01 is 1% faster.
Existing values remain selected. Invalid numeric drafts block Save.

## Verification

Actual command exits and sanitized logs are in [checks.json](checks.json).
Release build, 29 focused tests in4 suites and full494 tests in73 isolated runs
pass. The new production-shell regressions cover incremental speech, waiting,
Settings continuity, final drain, Stop without canceling source and bounded
Unicode cursor ordering. The initial test fixture omitted SSE choice index0;
initial and diagnostic exits1 are preserved. Fixing the fixture produced the
passing focused run; the production parser was unchanged.

Packaging rebuilt and signed the app. Fresh ZIP extraction passed strict/deep
signature verification, both executable modes0755, CLI help, ZIP CRC and all12
payload hashes. [Package metadata](package.json) records the immutable hashes.
Archive SHA256: `5a5ab3337854d9cb920a709805086ac81555c575dcd61f76e0a0ddf25aaf15d8`.

## Native checks and scope

Final packaged native GUI and process-attributed trace passed (exit0). Earlier failed runs
are retained under `gui/` and `privacy/`. First two failed a redundant AX Stop
selector; investigation also found the held-stream fixture compared content type
without its charset suffix. The third/fourth reached speech and Settings Stop,
then failed because Cancel returns to Welcome and the driver had not reopened the
chat. A fifth run exposed the sidebar row overriding its child identifier; a title fallback reopened the chat. The sixth reached the numeric check but a wrapper identifier resolved to a non-field. The final driver verifies exact native text-field values globally within the synthetic TTS editor and the visible speed explanation. A server latch requires
TTS admission before releasing the rest of the SSE source, independently proving
context Speak precedes generation completion.

The local candidate remains ad-hoc signed. Historical full privacy/UI/IME,
physical microphone, minimum OS, Intel, quarantine/notarization and real-provider
subjective listening gates remain open. Focused synthetic evidence does not close
those gates. No clipboard mutation or physical microphone capture is requested.


## Final native result

[GUI run](gui/run-20261124T150728Z-53688/run.json) and
[trace run](privacy/run-20261124T150652Z-53682-01/run.json) pass on the active
console account. Exact bundle executable hash matches package metadata; PID53720.
Accessibility and keyboard event posting were available. Microphone permission
was already authorized, never requested or used. Operator automation submitted a
synthetic chat, toggled thought inclusion off/on/off, right-clicked Speak while
the server held generation, observed native Speaking, opened Settings, observed
Speaking/Stop Audio, stopped playback and reopened the chat. Held-synthesis Stop,
late-response rejection, selection menus, numeric1/1.01 fields, visible1% faster
explanation, draft add/copy/Cancel and normal Quit all passed. The source latch
records release by first TTS admission. Core regressions separately verify catch-up
waiting and complete final-text draining.

Trace started before launch and retained4131 app-attributed rows. Temporary home
settings stayed mode0600 and unchanged; zero new files/bytes and zero canary hits.
No physical microphone or clipboard mutation. App exited normally; loopback port
closed; temporary home removed, trace stopped, no forced termination in final run.
This is focused evidence, not a full privacy matrix or OS/provider erasure proof.
