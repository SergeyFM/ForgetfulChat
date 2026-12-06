# Inkling 2 Mini streaming investigation — 2026-12-04

Scope: reproduce the five reported observations with the removed experimental
model/server Off workarounds absent. No model or oMLX files/settings were edited.
No runtime app change is justified by the reproduced results. Added focused
regressions and provider documentation; existing user settings were read only for
relevant model/thought/timeout declarations and were not changed.

## Environment and inputs

macOS 26.7.1 (25G241), arm64, Swift 6.4; project wrappers selected SDK 26.5.
Local OpenAI-compatible chat endpoint, provider `mac`; exact models
`Inkling-2-Mini-U-MLX` and `Inkling-2-Mini-U-MLX-mtp`. No auth needed for these
synthetic probes. Request temperature 0, stream true, output cap 1024 (native
long probes 512). Prompts: 13 × 17 and 7 × 29, requesting only the integer.
Native long prompts contained 6000 identical synthetic record lines (408071
characters including the final question). No private conversation was submitted.

The configured provider uses automatic native/marker thought extraction, 120s
first byte, 60s idle, 1800s total. Both model declarations use reasoningEffort;
Off serializes as `reasoning_effort: "none"`. Native `"0"` was separately tested;
no assumption equating either value with actual server-side disabling was made.

## Reproduction results

| Report | Current result | Attribution supported by evidence |
|---|---|---|
| Off shows Thought | Reproduced for both models with configured Off (`none`) in app state and GUI; native `0` also returns reasoning | The server emits `delta.reasoning_content`; default parsing displays it separately. The effort control requests server behavior; it is not the thought visibility/parsing control. |
| Answers `221221` / `203203` | Not reproduced; native two-turn streams, app multi-turn state and GUI return exactly `221` / `203` | No demonstrated app duplication defect; old workaround-era output is not evidence against current native handling. |
| Analysis in normal answer then repeated result | Not reproduced in clean native streams or automatic app parsing | Native reasoning stays separate. No speculative text stripping/deduplication added. |
| Single-turn passes, multi-turn fails after reasoning | Not reproduced in retained app conversations using high → Off/none → native0 | Exact answer per turn, native thoughts retained for display, earlier thoughts excluded from outgoing request history. |
| Long prefill/heartbeats | Native first text after 154.77s / 160.17s; production app result recorded below | Server empty-content assistant frames arrive during prefill. They carry bytes for idle timing, no transcript text. Total timeout stays fixed. |

`native-short.json` records four native results. `store-short.json` records six
production RequestBuilder → ChatsStore → RequestCoordinator →
EphemeralStreamTransport results: for each model, high/221, none/203, 0/221.
All completed once with reasoning and exact answer. Saved synthetic `.sse` files
are direct native responses, including reasoning from these synthetic arithmetic
requests; they contain no private prompts or credentials.

Native long probes: Mini finished in 156.47s, MTP in 161.64s; each returned one
`221`, 191 reasoning characters. First body arrived at 4.40s / 9.02s; maximum
inter-line gap approximately 10.02s. Each stream has 16 empty-content role frames
(including the initial frame), not `model: keepalive` frames or comments. The
initial probe's `declared_keepalive_frames: 0` therefore does not mean absent
heartbeat traffic. Per-model `*-long.json` distinguishes these counts.

## Packaged GUI and privacy boundary

Used the existing active console account. AX accessibility and keyboard event
posting preflight passed. No microphone, clipboard, browser handoff or external
save action was invoked. Launched the existing normal 0.2.6 bundle through
LaunchServices with a verified temporary Foundation Application Support directory
and a credential-free synthetic config. Runtime binary SHA256:
`b285b44ab321f5337f1915047b457aaf2f2997495f0b8b141899d3983d0a7981`.
This is the existing release binary; the current-source release build also passed.

Mini PID 68483 and MTP PID 68515 used the same two prompts in one chat per model.
The AX dumps show `Thinking level` value `off`, separate Thought text areas, and
exact answer text areas `221` and `203`, without duplicates. Model-specific
`*-gui-results.json` and `*-gui-turn*.txt` retain actual metadata/UI results.
Both quit through Cmd+Q and the native confirmation. Owned PIDs no longer run.
Settings were byte-identical after each run; the temporary home contains only its
0600 config, with no synthetic transcript canary hits (`gui-cleanup.json`).

Continuous `fs_usage` started before each launch and stopped after Quit. The
sanitized traces contain 3057 Mini rows and 2735 MTP rows;
trace summaries include read-only opens in the broad “write-like” category.
These are scoped functional GUI traces, not a new complete PRIV-01..06 or R-12
acceptance claim. OS caches/services, provider retention, swap and inaccessible
OS artifacts retain the existing specification limits. Temporary owned test
resources are cleaned at handoff; services remain running.

## Verification and retained diagnostic failures

- `sh scripts/test-core.sh --filter 'InklingStreamingTests|RequestBuilderTests|ThoughtExtractorTests|RequestCoordinatorTests|EphemeralTransportTests|TranscriptStreamingTests'`: initial 62 tests/6 suites passed, exit 0 (`focused.log`).
- After strengthening completed-thought history and actual role heartbeat coverage, focused 15 tests/2 suites passed, exit 0 (`final-focused.log`). Final integrated verification is recorded below.
- `sh scripts/build.sh -c release`: exit 0 (`build.log`). That initial compilation did not package or publish; the subsequently requested UAT is recorded below.
- Temporary coordinator replay of all six native captures at byte strides 1, 17 and whole-response: 18 replay cases, one enclosing test passed, exit 0 (`replay.log`). No answer duplication or thought leakage, one terminal per replay.
- Explicit serial live store probe: six turns passed, exit 0 (`store-serial.log`).
- The initial live attempt overlapped the native long MTP request and failed after approximately 30s without a diagnostic category. An instrumented repeat confirmed HTTP 409, server exclusive-model busy rejection (`store.log`, `store-retry.log`). This was provider contention, not a transport timeout. Subsequent provider tests were serial.
- Initial GUI harness omitted New Chat on an empty launch; composer lookup failed before any request. Fixed the driver to create the first chat and reuse it for turn two; cleanup completed (`gui-initial-failure.log`).
- Initial long store driver used `submitText`, the audio-recognition entry point, and correctly hit its 64 KiB audio transcript cap (`store-long.log`). Corrected the fixture to use the normal composer draft/send route. No production cap was changed.

## Final production transport result

The corrected normal composer/send probe completed before the user instructed
that the local server was needed by another project. Eight turns passed, exit 0
(`store-long-corrected.log`, `store-long-results.json`). Each model retained its
three earlier short turns and then sent a 438050-character synthetic prompt.
The long turns completed in 173.52s (Mini) and 173.23s (MTP), each with exactly
`221` and 356 separate reasoning characters. The configured 60s idle timeout
did not cut off this several-minute prefill. The probe asserted actual serialized
effort values and exclusion of earlier reasoning from context. `store-probe.swift`
archives the temporary driver outside the test target for audit; do not run it
while the server is in use. No live probes remained at the user's stop request,
and no further local requests were made.

## Final offline checks and handoff

After the instruction to leave the local LLM alone, only stub/pure tests ran:
63 tests in 6 suites passed, exit 0 (`offline-final.log`). The release build
recorded above predates the no-release instruction and was compilation only;
no release/package was created at that stage. `python3 scripts/check_docs.py`
passes, exit 0 (`docs-check-final.log`). Its initial run failed because the
requirements evidence mirror had not yet been synchronized; the three register
rows were updated without changing requirement definitions/status/weights
(`docs-check.log`). `git diff --check` passes. Workspace changes remain
uncommitted. The user initially deferred releases, then explicitly authorized the local UAT checkpoint below.

## Changes and limits

Permanent regression coverage checks native reasoning with split numeric answer
chunks across consecutive extractor instances; arbitrary byte splits; six-minute
heartbeat timing without sleeping; empty-role/comment/declared heartbeat handling
through the coordinator; and exclusion of completed assistant reasoning from
future context. The existing parsing, timeout and request wire contracts are
unchanged. No model-name heuristic, workaround, hidden reasoning suppression,
cumulative-delta guessing or numeric answer deduplication was introduced.

These synthetic examples cannot establish that every future prompt or server
version behaves identically. The removed workaround-era failures cannot be
reconstructed without the old raw responses; they were not re-enabled. Full
platform/privacy/release acceptance is not newly claimed.

## Subsequently authorized local UAT — 0.2.7-uat.20261204.1

The user's final instruction explicitly requested a UAT package with testing
without the local model. Created a new, non-overwriting local UAT directory
`release/0.2.7-uat.20261204.1/` using
`python3 scripts/package_release.py --version 0.2.7-uat.20261204.1` (exit 0).
Normal 0.2.6 is unchanged. No publication or notarization. This checkpoint carries
regression/documentation evidence; no runtime defect fix was invented.

Fresh extraction verifies ZIP CRC, all10 manifest payload hashes,0755 executables,
strict/deep ad-hoc signature, and bundled CLI template/validate. Archive SHA256:
`60ba1fccc70de968a05d4c8cee603d7b77dc3569f55a17b7c60817a953b27278`.
Metadata: `uat-package-validation.json`.

Fresh-extracted exact UAT bundle launched through LaunchServices in the active
console account, PID80983, binary SHA256
`7e69b7c4595dd8d353703a154ebc92d4a6852f203eda2fad6ae095909b4ac2ea`.
Synthetic settings point exclusively to a standalone HTTP stub bound to an
OS-assigned port; it does not forward requests. Two chat requests received
native reasoning, empty-role/comment/declared heartbeat frames, split numeric
answer chunks and stop/DONE. AX confirms one221 and one203 answer node,
separate thoughts, Off selected and no heartbeat text. Stub metadata confirms
actual `reasoning_effort: none`, stream=true/n=1, second-turn assistant history
exactly221, and no thought replay (`uat-stub-requests.json`). No local inference
service was contacted during UAT validation. Other project/Qwen state was not
inspected or changed.

Native normal Quit succeeded, PID gone. Config bytes unchanged; the synthetic
home contains only0600 config, no thought canary hit. Continuous process-filtered
trace from before launch until after Quit has3767 rows (`uat-fs-sanitized.txt`).
The owned stub/tracer/app are stopped and temporary homes cleaned. Results and
AX observations: `uat-gui-results.json`, `uat-gui-turn*.txt`, `uat-gui.log`.
The same scoped privacy/platform limitations above apply; this is a local ad-hoc
UAT checkpoint, not a fully certified distribution.

Final UAT full verification: `env -u FC_RUN_LOCAL_PROVIDER_TESTS -u FC_INKLING_PROBE -u FC_INKLING_LONG sh scripts/test-core.sh` passed522 tests in76 isolated runs, exit0 (`full-offline.log`). Gated real-provider test was not enabled. Package and stub GUI drivers both exit0. Final docs consistency and diff-whitespace checks pass.
