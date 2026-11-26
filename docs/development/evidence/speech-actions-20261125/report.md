# Settings drafts and reply speech actions — 2026-11-25

User-authorized direct Codex follow-up; candidate `0.2.4-uat.20261125.1`,
macOS26.7.1 (25G241) arm64. No private settings were read or changed. Dates in
native recorder artifacts retain their actual UTC timestamps; this report uses
the client-provided calendar date.

## Behavior and investigation

Clear Settings precedes Import/Export and replaces the entire editable draft with
empty-provider defaults. Neither Clear nor Import commits to the repository or
disconnects chats until Save. Cancel restores committed values. Export remains an
explicit save of the visible draft. The settings footer explains Save/Cancel.

Reply speech exposes message-local Pause/Resume and Stop, including synthesis and
source waiting. Pause keeps decoder position and gates new playback; native pause
suspends the watchdog, and resume rearms from remaining audio plus grace. Stop
retires the generation and joins the owned playback task. Settings preserves pause.
User/assistant Delete labels became trash icons with accessible names/help. Reply
copy/speak/regenerate/image/delete/error-retry actions have descriptive hover help.

Inspection found that explicit speech awaited the entire current playback before
issuing each next synthesis request. This added provider request latency between
chunks regardless of sentence grouping. Explicit static/selected/live-follow
speech now prepares one encoded chunk ahead while the prior response plays. The
playback ceiling is admitted before the next encoded lease; only one decoder runs.
At low memory, pre-transport admission falls back to serial requests after prior
playback releases its lease. No cap increase, unbounded queue, disk staging or
provider-error retries. Existing adaptive splitting is retained; both encoded and
playback leases settle on Stop/error/normal completion. Continuous Voice Mode's
capture-safe supervisor is unchanged. Provider-generated pauses within a returned
chunk and slow synthesis can still be audible; no claim of subjective real-provider
latency improvement or silence trimming is made.

## Checks and package

Actual exits/logs in [checks.json](checks.json). Full498 tests/73 isolated runs
pass. Focused36/5 pass, covering lookahead during held playback, bounded request
order, pause gates, Settings continuity, Stop cleanup, low-memory serial fallback,
clear/import draft-only behavior and explicit clear commit. Earlier focused42/6
and35/5 passes are retained. An initial release build exited1 because the app
module tried to access the core-internal default factory. A public transactional
SettingsStore.clearDraft entry point fixed the module boundary; later release
builds and packaged rebuild exit0. No runtime default contract was changed.

Fresh ZIP extraction passes strict/deep code signature, both executable modes0755,
CLI help, ZIP CRC and all12 payload hashes. [Package metadata](package.json) records
archive and app hashes. Local ad-hoc candidate only; historical full privacy/UI/IME,
physical microphone/minimum OS/Intel/quarantine/notarization and real-provider
listening gates remain open. Focused trace does not prove OS/provider erasure.

## Native evidence

Final native GUI and process-attributed trace pass (exit0). Fixtures use a temporary
app home, loopback chat/TTS, synthetic WAV/text/settings; no physical microphone
capture or clipboard mutation.

The initial native attempt exited1 at playback-start. Its metadata journal shows
the correct first TTS request, followed by a lookahead request rejected by the
legacy exact-first-sentence mock. This is a fixture incompatibility with the new
producer timing. The pause fixture now retains role/paragraph/terminal SSE events
and omits unrelated code/table chunks, so the shared held-response cancellation
scenario retains its separate second request. Multi-chunk prefetch/ordering is
covered by production-shell regressions, not inferred from this one-chunk native
pause fixture. The failed native/trace artifacts remain preserved.

The second native attempt passed reply Pause/Resume (including11.5 seconds paused
against an eight-second fixture), message Stop/help and held-response checks, but
the Clear assertion mistakenly counted the provider-list container itself as a
provider. The corrected harness accepts only UUID-suffixed provider IDs. No product
change or weakened behavioral assertion was needed for either native fixture fix.


## Final native result and cleanup

[GUI run](gui/run-20261125T061854Z-63018/run.json) and [trace run](privacy/run-20261125T061817Z-63013-01/run.json)
ran from the active console account on the exact packaged executable, PID63037.
Accessibility and keyboard posting were available; microphone permission was
already authorized, never requested or used. Automation submitted synthetic text,
started native reply speech, paused11.5 seconds (longer than the original ten-
second watchdog for the eight-second WAV), verified paused state/Resume help,
resumed, used reply-local Stop, checked Delete help and no late playback. Held-
synthesis Stop/released-response rejection and output selection menus also passed.

Settings Clear emptied draft providers, Cancel restored the original saved TTS
profile, and draft add/copy/Cancel and normal Quit passed. Underlying clear/import
Save/Cancel repository behavior is separately verified by core tests. No GUI
import file chooser/Save-to-real-config was exercised. No clipboard mutation or
physical capture. Synthetic settings unchanged at0600; zero new files/bytes and
zero canary hits. No audio staging. Mock port closed, app exited normally, temporary
home removed and tracer stopped. The trace retains3919 app-attributed rows. Owned
app/helpers are absent after cleanup. No implementation task remains for this request.
