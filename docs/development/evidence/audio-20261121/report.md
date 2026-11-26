# Audio 0.2.0 validation — 2026-11-21

Status: implementation, full core verification, live synthetic provider roundtrip
and candidate GUI/privacy checks pass. Final 0.2.0 package validation also passes (recorded below).
This is a local ad-hoc package, not notarized public-release acceptance.

## Environment and implementation

macOS 26.7.1 (25G241), arm64, Apple Swift 6.4; the active driver account matches
the console. The project is on `codex/audio-support`. Existing requirement
IDs/definitions/weights and the SPEC §12 approval audit are preserved.

Added typed TTS/STT profiles, independent defaults and per-chat choices; speaker
controls for assistant Markdown/thought blocks; Dictate appending into the latest
composer; Voice Mode with capture → transcription → ordinary chat → speech.
Microphone capture is inactive during processing/playback. Stop, navigation,
message/chat deletion and quit invalidate late callbacks and release audio work.
Requests use bounded ephemeral transport. Native capture produces mono PCM16 WAV
in memory; playback validates the actual returned encoding and metadata.

## Commands and actual results

| Check | Actual result | Artifact |
|---|---|---|
| `sh scripts/test-core.sh` | exit 0; 463 tests, 68 isolated runs | `release/full-core.log` |
| Focused provider/settings/controller suites | exits 0; 10 + 2 + 11 tests | `core/focused-tests-provider-cancel-fix.log`, `core/focused-tests-settings-final.log`, `core/audio-controller-tests-uuid-stop.log` |
| `sh scripts/build.sh -c release` | exit 0 | `release/release-build.log` |
| Production-client live synthetic TTS → WAV → STT | exit 0; expected phrase matched; 18,225 speech bytes, 76,820 WAV bytes | `live/roundtrip.json`, `live/probe-live.log` |
| Private settings import through FileConfigRepository | exit 0; 2 profiles added; non-audio settings preserved; mode 0600 | `live/private-profile-import.json` |
| Candidate package/fresh extraction | CRC, 10 payload hashes, mode 0755, both strict signatures and executable hash match | `release/candidate-package.json` |
| Candidate synthetic GUI + process filesystem trace | exit 0; 3,487 attributed rows; normal quit | `privacy/run-20261121T195334Z-13876-01/run.json` |
| Documentation/diff checks | exits 0; 18 requirements, weight 69, 85 cases, four diagram pairs | final documentation check recorded with the release |

The selected SDK fallback and existing CLT linker search-path warnings are retained
in logs; successful exits are not inferred from warning-free output.

## Packaged candidate GUI/privacy scope

Exact candidate executable SHA-256:
`3f86f8a1fc524cf9638d9b3331e830897fe3bf2da2e2df3318c2f456ac186706`.
LaunchServices matched the fresh extracted bundle. PID 13923 stayed alive for
19.28 seconds and quit through its ordinary app menu. Accessibility/event-posting
preflight passed; no permission was requested or changed. The helper's microphone
authorization reading is not a grant/capture test of the packaged application.

The synthetic chat produced paragraph/code/table blocks with three distinct
speaker controls. One block's exact text reached TTS, requested as MP3 while the
mock returned WAV. Playback Stop passed. A second response was held until Stop,
then delivered; no late playback occurred. TTS/STT selectors and Dictate/Voice
Mode controls were observed. Settings Add TTS/Copy created a fresh row identity;
Cancel discarded the draft. The mock saw one chat, two TTS and zero STT requests.
No physical microphone, room audio or clipboard operation was used.

The monitored home retained only its unchanged mode-0600 fixture config: zero
new files, zero content canary hits, no staged audio. The 3,487-row process trace
contains no write/pwrite/rename/unlink/mkdir operations in its operation summary.
`open` calls are conservatively listed as write-like by the wrapper, including
ordinary library/font/config reads; they are not treated as evidence of writes.
The server, test app, tracer and temporary home were cleaned up. This is scoped
output/transport evidence, not the entire privacy matrix.

## Repairs and evidence integrity

Initial component compilation/fixture failures and a cancellation-result defect
are retained in `core/`; the corrected suites pass. All worker calls later failed
at a real usage limit; root reconciled ownership and continued sequentially.

GUI attempts exposed harness defects, with their failed results retained: startup
AX-tree timing, an outdated speech-status literal, a wrong Settings shortcut,
and termination observation. The isolated OS-PID diagnostic proves the app had
exited while NSRunningApplication's cached state stayed stale. The driver now
uses the owned app's Quit menu and OS PID disappearance, with no global Quit
keyboard event. The product binary was unchanged through these harness repairs.
The first disposable live-probe SDK setup omitted its root; that setup failure
was corrected before the successful provider request.

## Remaining operator/platform checks

SPEECH-03/04 and UI-10 remain partial: no controlled physical/virtual microphone
utterance was supplied. On the final app, select the saved STT/TTS profiles, allow
microphone access after Dictate, speak a synthetic phrase and verify append-only
behavior; then start Voice Mode from an empty draft, verify one response and Stop.
Record the actual device, app permission, bundle/PID/build and privacy trace.
Permission denial, cancellation and native PCM encoding are covered by deterministic
components, not claimed as OS microphone GUI coverage.

Full PRIV-01..06, force quit during capture, IME, macOS 14, Intel and actual
quarantined-download first launch remain open. Only arm64/current macOS was
checked. Developer ID signing/notarization is unavailable. OS swap/crash artifacts,
external copies and provider retention are outside app-controlled cleanup.

No endpoint, credential, raw provider configuration, audio or transcript is
included in shared evidence or the release. The live probe used synthetic fixtures
in private temporary storage; those fixtures were removed.

## Final 0.2.0 artifact

`python3 scripts/package_release.py --version 0.2.0` exited 0. Final archive
CRC, all 10 payload hashes, external checksum files, mode 0755 and original/
fresh-extracted strict signatures pass. Private configuration files are absent;
no new private endpoint or long-secret matches were found. One configured URL
coincides with an already-present generic loopback default in baseline source;
it is counted separately rather than mislabeled as newly distributed settings.
See `release/final-package.json`.

Archive: `release/0.2.0/ForgetfulChat-0.2.0-arm64.zip`.
SHA-256: `316e1047cb06c6f24c3882101a8ba7523efc95412ab5f54b924de6e1ca2fb896`.
Final signed executable SHA-256:
`c51f3045b1ec6a7c0e46b6806f8de305e4476746093f0dbbb1ae78227962c525`.
It differs from the signed candidate, so the actual final extraction received
its own GUI/trace run rather than inheriting candidate binary evidence.

That run exited 0: PID 14537, 19.25 s liveness, matched LaunchServices bundle,
normal app-menu Quit, 3,479 attributed filesystem rows. All three block controls,
exact block TTS, playback Stop, held-response cancellation/no late playback and
settings Add/Copy/Cancel passed again. Temporary home stayed at one unchanged
0600 fixture file, zero new files/canary hits and no audio staging. App, server,
tracer and test home were cleaned. Actual result:
`privacy/run-20261121T200220Z-14518-01/run.json` and
`gui/run-20261121T200255Z-14523/run.json`.

This remains a tested local arm64 package with the operator/platform limitations
above. Nothing was uploaded or published. Private profile/probe scratch is
removed after the successful explicit settings import and archive scan.
