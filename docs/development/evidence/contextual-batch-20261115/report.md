# Provider defaults, visible prompts and contextual images — completed, 2026-11-15

Delivery: **0.1.0-uat.20261115.5**, macOS 26.7.1 (25G241), arm64.

## Completed user checklist

- [x] Each chat provider has **Default for new chats**; each image provider has **Default for image generation**. Selecting another replaces the singular saved ID for that type and clears the prior checkbox. The current default cannot be unchecked into an ambiguous state; choose another profile to change it.
- [x] Local Qwen and Stable Diffusion are the initial defaults, including legacy settings with a different primary image profile. Existing profiles/auth and explicit saved choices survive; missing SD may be supplemented as an additional profile. New chats inherit available previous choices and use defaults when those are absent.
- [x] **System Prompts** openly exposes tall editable **Global system prompt** and **Image prompt instructions** fields. The global text accompanies all LLM requests; image instructions apply only to prompt preparation. Provider/chat instructions retain their precedence. Empty fields are respected; there is no hidden orchestration system instruction.
- [x] “write a story about a butterfly” → “generate 3 pictures based on the story” runs one preparation call and three image calls. The originating story request accompanies the completed story, preserving its subject even when the prose uses pronouns.
- [x] “generate an image based on the chat” and “generate 2 images based on the chat” analyze eligible text in the current conversation and prepare one prompt. Thoughts, attachments, image turns and incomplete answers are excluded. Unused attachments/new drafts remain pending.
- [x] Each counted batch reuses the exact prompt/destination/parameters. Images run serially with distinct supported seeds; only the first adds the prompt turn. Counts 1–8 are supported; invalid/overflow counts fail locally without consuming text. Stop/error/deletion/quit drops remaining admissions and preserves completed results.
- [x] Memory admission now reserves pixel capacity for the configured output size and available session capacity; decode enforces that bound before materializing pixels. The 256 MiB session cap and global image caps remain intact. Retained small images no longer block subsequent batches through a global-max reservation.
- [x] Project specification, provider/privacy contracts, diagrams, README, acceptance evidence and completion checkpoints updated; approval baseline and canonical requirement definitions/weights preserved.

## Verification

Final `sh scripts/test-core.sh --no-parallel`: **335 tests / 43 suites**, exit 0.
Focused memory/context regression: 7 tests / 2 suites, exit 0. Earlier focused
settings/context/compound checks: 13 tests / 3 suites, exit 0. Final release build
and packaging exit 0. ZIP CRC, every content-manifest payload hash, packaged quick
start and original/fresh-extract strict signatures pass; delivery hashes are in
package-verification-delivery.json. Scoped diff and docs checks pass.

Initial compile failure was a test using Set<JSONValue> despite its non-Hashable
contract; it now checks numeric seed uniqueness. An old preset equality test
expected no supplemented SD profile; it now checks preservation of customized
profiles plus the newly authorized SD/default supplementation and idempotence.
No runtime safety assertion or deadline was weakened.

## Actual packaged GUI and real local models

Existing active console account, existing Accessibility/input permissions, isolated
temporary HOME/CFFIXED_USER_HOME and credential-free synthetic fixtures. No
clipboard actions or permission changes. Actual bundle/PID/build receipts are
recorded in validation.json. .4 supplied the initial settings/control checks;
delivery .5 repeated saved prompt/default resolution and the full live sequence.

The fixture deliberately placed Other chat and Other image first in the lists;
initial New Chat still selected Local Qwen and Stable Diffusion. Both defaults
were changed to the Other profiles and saved. After Quit/restart, a fresh chat
selected those saved choices. Selecting Qwen/SD again changed the old controls
from value 1 to 0 independently per type; default-controls.log records the actual
values. Both prompt fields were edited and saved. A later synthetic global edit
was canceled and did not persist. Save/edit actions made no provider requests.
Delivery .5 restored the saved Qwen/SD choices and edited prompt text after restart.

Real services: **Qwen3.8-27B-U-MLX-8bit:no-mtp** on loopback, and native Stable
Diffusion checkpoint **CyberRealistic_FINAL_FP16**, 512x512, 8 steps. A bounded
loopback relay forwarded actual requests and recorded only metadata (prompt
hashes/seeds, model IDs, system-message hashes, response sizes/hashes). It stored
no raw prompt, credentials or image bytes. AX/screenshot artifacts contain only
synthetic story/image test content. No service settings were modified.

Delivery .5 ran, in one chat:

1. “write a story about a butterfly” completed on Qwen.
2. “generate 3 pictures based on the story” prepared one butterfly prompt and produced three images; the same prompt hash accompanied seeds **694877172, 694877173, 694877174**.
3. “generate an image based on the chat” prepared a new prompt and produced one image, seed **694877176**.
4. “generate 2 images based on the chat” prepared one prompt and produced two images using the same hash, seeds **694877178, 694877179**.

All six images remained in the same chat; all six seeds were distinct.
Delivery-sequence.log, relay.jsonl and the three *-delivery.ax snapshots record
actual completion/counts. delivery-six-images.png shows the final visible result.
The first delivery image prompt explicitly identifies a butterfly. Four real
Qwen completions and six successful SD requests occurred in the delivery run.
System-message hashes match the saved Global instruction for ordinary chat and
Global + visible Image instructions for each preparation call, confirming the
settings are actual request inputs rather than explanatory UI only.

Diagnostic .4 completed three story images and a singular chat image, then the
next image failed before networking because the old worst-case pixel reservation
left insufficient space alongside retained results. two-failure.png/ax and
diagnostic-relay.jsonl preserve this failure. A new coordinator regression with
16 MiB retained payload and the full delivery six-image run verify the repair.
The original story preparation omitted the originating user subject and Qwen
inferred a dragonfly from ambiguous prose; delivery includes the original
butterfly request and produces a butterfly prompt. A generic AX press did not
select the segmented System Prompts control; a native click worked. The diagnostic
model-run launch observer timed out during code repair; the owned app was later
explicitly quit and its PID exit verified. Final delivery quit/termination was
observed normally.

## Cleanup and remaining limits

All four owned app PIDs exited after explicit Quit. Personal settings hash stayed
unchanged. The temporary home contained only explicitly saved config.json and
was removed. The owned relay stopped and its port closed; real model services
were left running. This is scoped GUI/snapshot evidence, not continuous OS or
filesystem privacy tracing. Minimum macOS14/Intel, quarantine, production privacy
trace and real IME acceptance remain open. Image semantic quality remains
provider-dependent; APIs without seed support receive no invented seed field.
Native Hermes ledger tools were unavailable; approval database and measured usage
were not invented. Workers released disjoint scopes before integration/review.
