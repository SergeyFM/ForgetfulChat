# Short image follow-up correction — completed, 2026-11-15

Delivery: **0.1.0-uat.20261115.6**, macOS 26.7.1 (25G241), arm64.

The parser previously required an explicit “based on the story/chat” reference.
The user-reported “make 3 images” therefore fell through to ordinary LLM chat.
The contextual suffix is now optional only for a fully subjectless explicit
image command. It uses the latest completed answer and its originating request
through the existing visible-instruction prompt preparation and bounded batch.

## Completed checks

- [x] Exact “write a story about an ant looking for home” → “make 3 images” workflow.
- [x] Adjacent bare forms/counts: generate 2 pictures, create an image, Please make three images.
- [x] No context, zero/negative/overflow/out-of-range count preserves the draft and makes no model call.
- [x] Quoted/negated/questions/prompt-writing requests stay ordinary chat; explicit subjects are not consumed by the follow-up grammar.
- [x] Prior explicit story/chat/compound paths, cancellation and shared-prompt/distinct-seed behavior remain covered.
- [x] Missing-context wording now asks for a completed story/description or image subject.
- [x] Project contracts, diagram, README, existing requirement evidence and completion checkpoints updated without changing baseline approvals/definitions/weights.

Focused check: 17 tests / 4 suites, exit 0. Final full serial suite: **338 tests /
44 suites**, exit 0. Release build and package exit 0. ZIP CRC, every content
manifest hash, short-follow-up packaged quick start and original/fresh-extract
strict signatures pass. Delivery hashes are in package-verification.json.

Initial focused/full checks exposed a throwing-call expansion issue in the new
Swift Testing #require expression. Separating parsing from the macro corrected
that test-only compile failure; both initial logs and final passes are retained.
No product assertion or safety limit was weakened. Worker handoff was reviewed
and ownership released before coordinator integration/checks.

## Actual native GUI and real models

Delivery bundle path/PID/OS/permission receipts are in validation.json. Existing
active console, temporary HOME/CFFIXED_USER_HOME, synthetic credential-free
settings, no permission changes and no clipboard actions. LaunchServices opened
the exact .6 bundle and observed termination of PID 73100.

The exact user messages were entered in the same chat, without adding a
“based on” suffix:

1. **write a story about an ant looking for home** — real local Qwen3.8-27B-U-MLX-8bit:no-mtp completed the story.
2. **make 3 images** — the app asked Qwen once to prepare the image prompt, including the originating ant request and completed story.
3. Real native Stable Diffusion (CyberRealistic_FINAL_FP16, 512x512, 8 steps) completed three images in that chat. AX verified three Generated image controls and the screenshot was visually inspected.

A metadata-only loopback relay forwarded actual API traffic. It recorded two
Qwen completions and three successful image completions; all image requests had
one identical prompt hash and distinct seeds **1327790999, 1327791000,
1327791001**. The prepared prompt described a tiny ant finding shelter in an
ancient tree. Raw requests, credentials and image response bytes were not logged
by the relay. AX/screenshot evidence contains only synthetic test content.

Artifacts: ant-story.ax, followup-progress.ax, three-images.ax/png, relay.jsonl,
validation.json and the retained check logs. This verifies packaged application
routing and presentation against real local services, rather than only separate
API calls or a mock.

After explicit Quit, the owned app PID exited and LaunchServices reported
termination. Personal settings hash was unchanged. The temporary home contained
only the supplied config.json; it was removed. The owned relay stopped and its
port closed. Real services were left running. This is scoped snapshot evidence,
not continuous OS/filesystem privacy tracing. Minimum macOS14/Intel, quarantine,
production privacy trace and real IME acceptance remain open. Image content quality
remains provider-dependent. Native Hermes ledger tools remain unavailable; no
approval database or usage totals were invented.
