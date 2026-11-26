# Universal image tool calling — completed local UAT

Work began 2026-11-15 and resumed/completed 2026-11-17. Delivery:
**0.1.0-uat.20261117.3**, macOS 26.7.1 (25G241) arm64. App and ZIP are under
`release/0.1.0-uat.20261117.3/`.

## Change and user-visible behavior

Natural-language Send uses one model-selected action flow, replacing the
production English phrase router. Every eligible request carries the visible
image-action policy and current-chat history. The LLM answers normally, asks a
clarification, or requests one generate_images tool action. The app validates
its arguments before serial image dispatch. Explicit /imagine and image context
menu/actions remain direct operations.

Settings → Providers → Image actions offers Native tool calling (default),
Structured JSON, and Disabled. Non-tool providers use the explicitly selected
fallback; the app does not automatically replay a potentially billed HTTP call.
Settings → System Prompts exposes Image action instructions and prompt/scene
guidance. There is no extra model or external service. Wire schemas and
validation remain app code. Both protocols require same_scene or
different_scenes mode: shared prompts must match; different-scene prompts must
be unique. Plain counted requests default to one representative shared scene.

Tool arguments/JSON envelopes stay internal and RAM-only. Prepared prompts name
the selected image destination. Counts 1–16, prompt 64 KiB, plan 1 MiB / depth 16,
one advertised tool/index 0 and one bounded schema repair are enforced. Stop,
partial output, failed transport and stale callbacks cannot execute a plan.
Executed images have no automatic retry. Explicit retry/regeneration preserve
the captured destination, and current-settings regeneration rebuilds the same
protocol with the original user turn. Queue FIFO, provider capture, fresh seeds
and newer drafts are preserved; planning turns never replace story content.

## Real-model results

Models: Qwen3.8-27B-U-MLX-8bit:no-mtp and CyberRealistic_FINAL_FP16.
Synthetic GUI fixtures used512×512 images and8 SD steps. Only metadata hashes,
counts, seeds and response sizes were observed by the loopback relay.

| Case | Actual outcome | Artifact |
|---|---|---|
| Exact “generate a picture based on the story” | Final .3 generated one image after a completed story | native-final-results.json / native-final-complete.ax |
| Intervening text-only red-ant prompt | No image for “Do not generate an image”; later story reference still prepared a blue-butterfly prompt | native-final-relay.jsonl / native-final-complete.ax |
| “generate 2 pictures based on the story” | .2 core check: two requests with identical prompt hashes and different seeds | native-v2-results.json |
| Butterfly forest and field from story | Two distinct self-contained prompts preserving blue butterfly details | native-v2-complete.ax / native-v2-relay.jsonl |
| “generate 2 pictures of a dog walking in the forest” | Two identical dog-prompt hashes, distinct seeds; earlier butterfly did not replace explicit subject | native-v2-results.json / native-v2-complete.ax |
| Busy FIFO and newer draft | Seven images completed in requested order; no queued turns left, unsent draft retained | delivery-v2-queued.ax / native-v2-complete.ax |
| Structured JSON story + 2 different pictures | Final .3: 2 LLM calls without tools, decoded story reply, 2 distinct image prompts/seeds and 2 visible image controls | structured-final-results.json / structured-final-relay.jsonl |
| Visible settings | Native protocol picker, editable action policy and corrected guidance visible; Cancel used | settings-provider.ax / settings-action-instructions.ax |

The seven-image .2 check used PID 84693. Final .3 used PID 84931 for native
and PID 85087 for structured mode. The final changes after .2 were Settings help
copy and ConfigModels comments; action/parser/store/coordinator/engine hashes
match, and native runtime system-policy hashes match. See core-identity-v2-v3.json.
All receipts confirm bundle fm.sergey.ForgetfulChat and the exact staged bundle.
Screenshots show decoded images in the app; an 8-step smoke is not image-quality
acceptance. Prompt/context correctness and execution are the tested boundary.

## Executable/package verification

- Final serial `sh scripts/test-core.sh --no-parallel`: exit 0, **382 tests / 52 suites** (tests-final-382.log).
- Focused scene-mode integration: exit 0, **56 tests / 11 suites** (scene-mode-focused.log).
- Final `sh scripts/build.sh -c release`: exit 0; final package --skip-build: exit 0 (build-delivery.log / package-delivery.log).
- ZIP CRC, all 10 allowlisted payload manifest hashes, original strict signature and fresh-extract strict signature pass (package-verification.json).
- Source fingerprints retained in source-sha256-final.json. Diagnostic candidates .20261115.9, .20261117.1 and .2 are preserved; **.3 is the delivery**.

## Actual failures and corrections

Initial focused run 34/8 had3 assertion issues (raw multiline-policy substring
matching and repair timing); the revised focused 41/9 passed. Integration 54/12
exposed current-settings regeneration omitting action fields; the common action
builder fixed it. Initial full 378/52 exposed an obsolete assertion assuming chat
had no system policy; it now verifies only eligible conversation turns and the
advertised tool. Passing 380/381 logs and final 382 logs are retained. The additional
current-settings planning regression restores the original user instruction even
when planning messages are normally excluded from future context.

Real .17.1 UAT exposed a semantic failure: the plain two-picture story request
produced two different prompts despite prose guidance. Required scene mode,
stronger visible defaults and deterministic list validation fixed that case;
.2 real UAT then passed shared-story, distinct-scene and direct-dog checks.
The initial diagnostic .9 completed its singular story image before interruption;
its launcher observation timed out while the app remained open. On resumption,
owned app/relay/home were cleaned and personal settings verified unchanged.

Driver-only issues are retained: wrong quit subcommand exit2 was corrected;
AXPress on a SwiftUI radio control was unsupported, while a native pointer click
selected System Prompts successfully. These are not claimed product failures.
No test requirement was weakened to pass. Logs sanitize local home/project paths.

## Operator and privacy boundary

Existing active console, accessibility and keyboard permissions were used;
permissions and clipboard were unchanged. Operator actions: LaunchServices launch,
New Chat, native typing/Send, queued submissions, Settings/provider and System
Prompts selection, Cancel, owned-window screenshot, Quit and fresh-home restart.
Metadata-only relay forwarded real service traffic; no credentials, raw prompts
or image bytes were logged. AX/screenshot evidence contains only synthetic data.

All owned app PIDs (including diagnostic 78394), relay and temporary homes are
cleaned. Each test home contained only supplied config.json; personal config hash
is unchanged. Real services remain running. See cleanup.json and diagnostic-cleanup.json.
Queue, arguments, plans and replay templates are RAM-only and budgeted; explicit
settings and development evidence are the permitted writes.

## Measured tokens

Native counters cover this approved task plus three direct workers, 147
measured responses. Cutoff **2026-11-17T05:50:28.662Z** excludes later coordinator calls and final
reply. Cached input/reasoning output are subsets, not extra tokens.

| Metric | Tokens |
|---|---:|
| Input | 19,073,606 |
| Cached input subset | 18,698,240 |
| Uncached input | 375,366 |
| Output | 79,256 |
| Reasoning output subset | 24,711 |
| Total input + output | 19,152,862 |

[Public usage summary](../../../../README.md#development-token-usage) · [Public usage summary](../../../../README.md#development-token-usage).
Historical Hermes exports remain unchanged. API duration and complete live-model
token usage are unavailable. The separate capability probe reported 495 local
Qwen tokens; this is not added to Codex counters or presented as all local usage.

## Remaining acceptance limits

Interpretation depends on the selected LLM and its tool/JSON compliance; no
universal natural-language guarantee is claimed. Invalid plans fail before image
dispatch. Sixteen-image coverage is executable store integration, not a 16-image
live-model or memory-soak claim. Continuous OS/filesystem privacy tracing,
minimum macOS 14/Intel, quarantine/Gatekeeper and real IME acceptance remain open.
The canonical requirement definitions/statuses and original approval audit remain
preserved. Native Hermes ledger tools were unavailable; three scoped native
collaboration handoffs and coordinator evidence are retained instead.
