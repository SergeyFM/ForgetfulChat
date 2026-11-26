# Chat blocks, long-story limits, gallery and image repeats

Completed 2026-11-17 in **0.1.0-uat.20261117.4** on macOS 26.7.1 (25G241) arm64.
Candidate app/ZIP: `release/0.1.0-uat.20261117.4/`.

## Requested behavior and result

| Request | Implemented behavior | Actual evidence |
|---|---|---|
| Copy a block without selecting it | Transcript right-click Copy uses the whole displayed block when selection is empty; selected Copy stays exact | Native pointer menu Copy copied 48 UTF-8 bytes with selection length 0 and matching hash; clipboard-menu.json |
| Delete from that menu | Deletes the owning message, releases its payload and removes it from future context; active/queued/candidate work is invalidated safely | Native pointer Delete removed the message text controls; unit cancellation/late-callback/context tests |
| Control context and generation | Settings → Providers → Context & Generation Limits exposes provider/model overrides, output field selection, sampling controls and reported capacities | Actual Discover Models GET reported 131072 context; native fields saved 65536 context and 16384 output; settings-limits.json |
| Long-story truncation | Partial answer remains completed; amber Generation limit reached points to the relevant settings | Real Qwen at 256 tokens showed the warning, retained partial story, no Request failed; truncated-warning.ax |
| Longer generation after changing settings | New local Qwen profiles use 16384 output tokens; existing saved values remain user-owned | Real request carried 16384 and completed a 1059-word /5614-character story without truncation; long-story-repeat.json |
| Browse enlarged pictures | Current chat gallery, Previous/Next buttons and Left/Right keys; no wrapping; click/Escape closes | Native 2-image opening on clicked image 2; all directions/buttons/boundaries/dismissals passed; gallery-results.json |
| “one more” after an image | Model requests repeat_previous; app reuses exact captured prompt and refreshes seed, including queued repeats | Real Qwen/SD pair shared prompt hash872b82b6b4839482… with seeds [126048529, 126048531]; long-story-repeat.json |

The real story finished at about 1059 words despite a higher requested target;
this verifies output-limit control and normal completion, not precise model word-count
compliance. The higher output setting permits longer responses; provider/model
behavior still determines the actual length.

## Provider/context contract

Reported capacities are optional metadata, never inferred from a model name.
Explicit Discover Models recognizes common numeric context/output fields, enriches
manual entries without replacing their identity/capabilities, and preserves
selection. The tested server reports max_model_len 131072 and no output maximum;
UI shows Not reported for the latter. Existing user settings remain unchanged;
only newly added Qwen profiles receive the 16384 default.

Context window is a client request budget capped by a reported server capacity;
it does not resize server KV caches or change server configuration. The builder
reserves the effective generation limit after model/JSON overrides and omissions,
uses encoded UTF-8 bytes plus role/tool overhead as a conservative proxy, and
omits oldest complete exchanges only. Instructions, latest request and incomplete
exchanges stay intact; required content that cannot fit produces a local error.
The transcript is retained. This is not an exact tokenizer or a measured context
throughput/memory claim. An omitted output limit leaves provider-default output
room unknown, as the UI explains. Reasoning can consume generation tokens.

Protocol reference: [Chat Completions parameters](https://developers.openai.com/api/reference/resources/chat/subresources/completions/methods/create).
Actual local metadata is recorded separately in provider-metadata.json.

## Exact image repeats and viewer lifetime

The visible image-action policy handles “one more” semantically through the same
native/structured action flow. generate_images accepts repeat_previous with an
empty images list and optional bounded count 1–16. The app supplies the prompt
from a completed image, never from thoughts, partial output or a model paraphrase.
A queued repeat captures its source when earlier work has finished. Explicit
replay retains its original source/destination. A missing source or invalid count
cannot invent a prompt or start images. Fresh seeds remain mandatory.

Last-image metadata stays at its chronological position in context; a compact
availability/last-operation state remains in required instructions so context
management can identify the operation. This is RAM-only task data; the behavioral
policy is editable. Captured prompt copies are included in the shared ledger.

The viewer keeps lightweight ImagePart values and decodes only the selected image.
It opens at the exact clicked message/part even for equal image bytes, disables
end buttons, and releases its gallery/decoded view on close. New/select/delete-chat
and text-message deletion dismiss it. No external viewer, save or window restoration
is introduced. User-message Delete removes the message; the existing chat title
remains independently editable.

## Verification and actual diagnostics

Final checked source covers **407 unique tests** in two complete processes:

- `sh scripts/test-core.sh --no-parallel --skip ImageGalleryNavigationTests`: exit 0, **402 tests / 55 suites**, final summary present (tests-core-final.log).
- `sh scripts/test-core.sh --no-parallel --filter ImageGalleryNavigationTests`: exit 0, **5 tests / 1 suite**, final summary present (tests-gallery-final.log).
- Focused feature run: exit 0, 32 tests / 6 suites (focused-pass.log).
- Release build and package --skip-build: both exit 0. ZIP CRC, all 10 payload hashes,
  original/fresh-extract strict signatures pass (package-verification.json).

An initial compile failed because Swift Testing's expectation macro could not
invoke a mutating selection method through its immutable captured receiver.
The tests now store the mutation result before checking it; navigation assertions
are unchanged. A monolithic serial attempt exited0 midway through the large
request-builder case **without a final summary** and is not counted as a pass.
Builder alone 11/1 and gallery+builder 16/2 passed. Own-process AppKit logs show
automatic-termination bookkeeping after native windows, but do not prove the exit
cause. The complete 402+5 isolation is retained instead of claiming an aggregate
pass. See the diagnostic handoff; no production termination workaround was added.

Native-driver differences were checked against actual state: AXPress returned
success without copying, while a real pointer menu click copied correctly; the
first Delete verifier incorrectly counted the unchanged chat-title text, while
the actual message text control was gone; an immediate post-Save disk read raced
the asynchronous commit, then persisted/wire values confirmed it; an immediate
click-dismissal check was unsettled, while activation/settle and native pointer
replay confirmed closure. No production patch was needed for these driver issues.
All actual attempts and final evidence remain recorded.

## GUI operator, settings and privacy

Exact staged bundle fm.sergey.ForgetfulChat, PID 88097, launched by
LaunchServices with bundle-path match in nativeTools-launch.log. Existing active
console/permissions were used; no permission changes. Actions: New Chat, type/Send,
right-click Copy/Delete without selection, explicit model discovery, native field
editing/Save, low/high output requests, queued image/repeat, native image opening,
Previous/Next and keys, click/Escape dismissal, Quit. Real models:
Qwen3.8-27B-U-MLX-8bit:no-mtp and CyberRealistic_FINAL_FP16; SD 512×512/8steps is a functional
smoke, not image-quality acceptance. The selected model's planning/fidelity remains
model dependent. The new 16-image maximum is bounded executable coverage, not a
16-image live soak.

Only synthetic text/images were used. The clipboard was initialized to a synthetic
sentinel before changing it; the whole-block copy hash matched, and an externally
restored synthetic sentinel survived app Quit. Prior private clipboard content
was not read or captured. The temporary home held only supplied/explicitly saved
config.json. Personal settings hash is unchanged, app/relay/home are cleaned,
real services remain running (cleanup.json). Metadata relay journals no credentials,
raw prompts or image bytes; AX/screenshots contain synthetic data. This scoped
check does not replace continuous OS/filesystem privacy tracing or provider/OS
retention limits.

## Measured development usage

Native task delta plus three direct workers, including the bounded runner
diagnostic, 133 measured responses. Checkpoint **2026-11-17T07:36:17.399Z** excludes later
coordinator calls/final reply. Cached input and reasoning are subsets.

| Metric | Tokens |
|---|---:|
| Input | 35,408,445 |
| Cached input subset | 34,965,760 |
| Uncached input | 442,685 |
| Output | 113,876 |
| Reasoning output subset | 63,325 |
| Total | 35,522,321 |

[Public usage summary](../../../../README.md#development-token-usage) · [Public usage summary](../../../../README.md#development-token-usage).
API time and full live-model usage are unavailable. The separate repeat probe
reported 1287 Qwen tokens; it is not mixed into Codex usage or presented as all
local inference usage. Historical Hermes exports remain untouched. Native Hermes
ledger tools were unavailable; scoped collaboration handoffs and coordinator
records preserve actual work/evidence without altering approval history.

Production acceptance still requires continuous privacy tracing, minimum
macOS 14/Intel, quarantine/Gatekeeper and real IME checks. Canonical requirement
statuses/definitions and the original approved specification table remain intact.
