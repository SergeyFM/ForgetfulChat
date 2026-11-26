# Scene prompts, queue and composer layout — delivery evidence

2026-11-15; **0.1.0-uat.20261115.8**; macOS 26.7.1 (25G241), arm64.
Candidate: `release/0.1.0-uat.20261115.8/ForgetfulChat.app` and companion ZIP.

## Requested behavior and outcome

- Image batches accept 1–16. Counts outside the range reject visibly. Store integration exercised a complete 16-image batch; live GUI generated four images.
- Exact request “generate 2 pictures of a dog walking in the forest” prepared one prompt through Local Qwen and generated two images through Stable Diffusion, with distinct seeds.
- Butterfly story followed by “generate 2 pictures of the butterfly in the forest and in the field from the story” prepared two different prompts using the story and requested locations, then generated both images. Forest prompt preserved the monarch in an eucalyptus grove; field prompt preserved the monarch in an open milkweed field. Planning turns are excluded from later story context.
- Different-scene requests require a complete, exact-count JSON prompt array; malformed, duplicate, empty, truncated or oversized plans reject before image dispatch. Settings → System Prompts openly exposes the editable Different-scene image instructions.
- Prompts sent during generation appear immediately with **Queued** and a **Delete** link. FIFO is bounded to 32 pending session submissions. Settings/provider destination are captured on admission; conversation context is built at execution. Cancelling an active request waits for its terminal acknowledgement before same-chat work starts. Deleting/resetting a chat drops its queued work.
- Both Return and Send enqueue. Queued story then story-based image instructions ran automatically in order while image generation was active. A newer unsent draft remained intact. A deleted synthetic queued prompt never reached either model.
- User turns identify the LLM or image destination/provider. HTML export includes destination and queue state.
- Transcript/composer divider moves and saves the input height. Native upward 80-point drag changed 150 → 230 points. Restart restored the editable composer to 230 points; no previous chat/draft survived restart. The preference persists without committing unrelated unsaved settings.

## Verification

| Check | Actual result | Artifact |
|---|---|---|
| Focused parser/plan/layout/queue | exit 0, 24 tests / 4 suites | focused.log |
| Integration | exit 0, 70 tests / 5 suites | integration.log |
| Final full serial test-core | exit 0, 359 tests / 48 suites | tests-final.log |
| Release build / package | both exit 0 | build.log / package.log |
| ZIP CRC / allowlisted payload SHA-256 | pass, 10 manifest hashes | package-verification.json |
| Original and fresh-extract strict signature | both exit 0 | package-verification.json |
| Delivery real-model native GUI | pass, 3 Qwen + 4 SD requests | validation.json, relay.jsonl, delivery-complete.ax/png |
| Queue/delete/Return/FIFO/provider labels | pass | delivery-queued-*.ax, delivery-sequence.log |
| Divider save/restart | pass, native composer height 230 | composer-restored-size.log, composer-restored.png |

Real local models: Qwen3.8-27B-U-MLX-8bit:no-mtp and CyberRealistic_FINAL_FP16; images 512×512, 8 steps. Metadata-only loopback relay forwarded to actual services and retained request hashes, counts and seeds rather than raw content. First two image prompt hashes match; last two differ. All four seeds differ: 439037025, 439037026, 439037028, 439037029. Deleted queued prompt and unsent draft hashes are absent from model requests.

## Operator, diagnostic findings and cleanup

Existing active console account and existing automation/accessibility permissions were used; no permissions changed and clipboard was untouched. Supplied synthetic configuration used a temporary app home. LaunchServices confirmed exact candidate bundle and processes: diagnostic .7 PID 75267; delivery .8 PID 75642; delivery restart PID 75754. Operator actions: launch, new chat, type/send, native Return, queue Delete, native divider drag, Settings/System Prompts, Quit, restart and inspect native composer size.

Initial transcript compilation referenced an internal snapshot property; switched to the public message property. Old busy/draft tests were updated for the authorized queue contract; fake cancellation tests now supply a terminal acknowledgement. These actual outcomes remain in compile-initial.log and tests-contract-update.log.

Diagnostic .7 exposed local-coordinate dragging moving its own coordinate origin; delivery .8 uses global coordinates and moves the full 80 points. A helper initially expected an AXButton for Delete; the native control is AXLink, and generic AX action succeeded. The basic AX dump did not expose divider value; native writable text-view dimensions verified restoration instead. Diagnostic .7 is preserved and is not the delivered candidate.

All owned app processes exited, relay stopped, temporary home removed, personal settings hash unchanged, real model services left running. Only supplied/explicitly saved config.json appeared in the temporary home. Queue content remains RAM-only; composer height is an authorized settings preference. See validation.json for actual cleanup flags.

## Measured development tokens

Native Codex task delta plus three newly spawned direct workers, GPT-6.1 Sol, 99 measured responses. Checkpoint cutoff **2026-11-15T15:55:44.447Z**. Subsequent coordinator work and final reply are excluded; cached input and reasoning output are subsets rather than extra tokens.

| Metric | Tokens |
|---|---:|
| Input | 38,100,232 |
| Cached input (subset) | 37,996,928 |
| Uncached input | 103,304 |
| Output | 97,711 |
| Reasoning output (subset) | 48,341 |
| Total input + output | 38,197,943 |

Reproducible counter export: [Public usage summary](../../../../README.md#development-token-usage), [Public usage summary](../../../../README.md#development-token-usage), generated by scripts/record-codex-task-usage.py. No raw conversation or private trace paths exported. API duration and local-model token usage were not reported and are unavailable; historical Hermes usage exports remain intact.

## Remaining acceptance limits

This is scoped component and local UAT evidence. No continuous OS/filesystem privacy trace was captured. Minimum macOS 14 / Intel, quarantine/Gatekeeper and real IME acceptance remain open. A 16-image run is executable integration coverage, not a claimed 16-image live-model or memory-soak result. Provider-specific unsupported seed fields are not invented. Canonical requirement statuses and the approved specification audit remain unchanged.
