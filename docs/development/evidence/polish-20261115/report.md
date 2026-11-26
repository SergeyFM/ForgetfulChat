# Provider controls and chat polish — completed, 2026-11-15

Checked delivery: **0.1.0-uat.20261115.1**, macOS 26.7.1 (25G241), arm64.

## User request checklist

- [x] Thought label/content gap is 2 points; thought/answer stack gap is 3 points. Display trims thought edge whitespace while retained/exported content stays exact.
- [x] Image prompt turns identify the image-model destination and captured model; image turns remain excluded from LLM context.
- [x] Native Stable Diffusion receives a fresh provider-safe seed for each explicit generation/test/retry/regeneration. Explicitly configured compatible-image seeds also refresh; standard APIs receive no unsupported field. Other captured inputs stay fixed.
- [x] Generate Test Image works for additional Stable Diffusion profiles without a manual Preview prerequisite and shows status/result beside its controls.
- [x] Allow non-loopback HTTP explained only: permits unencrypted remote HTTP; loopback HTTP and HTTPS do not need it. Behavior unchanged.
- [x] Qwen Preview Test Request and Test Connection target the selected valid draft, even when unrelated unfinished profiles prevent Save. Tests auto-preview, require confirmation and report progress/results; Save remains offline.
- [x] System prompt uses a multiline editor with a 110-point minimum and 130-point preferred height.
- [x] Chat icon and name share one selection button. Right-click retains Rename/Delete.
- [x] Composer has a white background and black text/caret.
- [x] Project specification, provider contract, diagrams, acceptance evidence and checkpoints updated without replacing the approval baseline or canonical requirement definitions.

## Actual validation

`sh scripts/test-core.sh --no-parallel`: exit 0, **314 tests / 37 suites**.
Final focused `ProviderControlUATTests|ImageSeedUATTests`: exit 0, 5 tests / 2 suites.
`sh scripts/build.sh -c release`: exit 0. Packaging: exit 0.
ZIP CRC, every content-manifest payload hash, original and fresh-extract strict
signatures pass; artifact hashes are in package-verification.json.

Earlier checks exposed a missing SwiftUI font helper, a nested test macro error,
and an obsolete fixed-seed assertion. These were repaired before final checks.
A parallel full run hit the existing socket deadline sensitivity; all four socket
checks passed in isolation and the complete serial run passed. Prior exits/logs
are retained; no product assertion or deadline was weakened.

## Isolated native GUI

Actual bundle/PID/OS, permissions and outcomes are recorded in validation.json.
Existing active console account; temporary HOME/CFFIXED_USER_HOME; synthetic
credential-free loopback providers. No permission changes or clipboard actions.
AX buttons, row selection and Unicode keyboard events drove the app. The helper's
old bundle-ID check was corrected in its temporary copy to match the actual
packaged fm.sergey.ForgetfulChat identity. An initial mock process did not survive
its shell session; the UI correctly displayed an unreachable-provider failure.
The server was restarted in a retained exec session before successful checks.

Qwen Preview displayed a redacted synthetic body without sending traffic;
confirmed Test Connection succeeded. Selected additional Stable Diffusion
Generate Test Image succeeded directly, twice, using seeds 334628412 and
334628414. The native SD path is shown in sd-result.ax; the metadata-only mock
journal deliberately classifies this non-OpenAI path as /other.

A real chat response streamed 300 synthetic thought lines and an answer. chat.png
shows grey thoughts, the small final thought/answer gap and white composer.
Reply Generate Image produced a validated synthetic image; image-chat.ax contains
“You → Image model: GUI smoke image mock · PRIVSCN-IMG”. A new chat was created,
then the existing chat's unified accessible button selected it without a menu.
image-chat.png shows the retained image and white editor. Qwen settings AX shows
the System prompt text area; the editor's height is defined in source, not measured
by this AX dump. Exact pointer clicks on separate icon/text pixels were not driven;
the shared button action and native accessible selection were checked.

After Quit, the owned app PID exited. Personal settings and temporary fixture
hashes were unchanged. The temporary home contained only its supplied config.json;
owned mock stopped, port closed and temporary home removed. These are scoped
snapshots, not a continuous OS/privacy trace. Real provider services, minimum
macOS/Intel, quarantine and real IME acceptance remain open.

Worker partial changes were reconciled after both workers stopped; final repairs,
integration and validation proceeded sequentially. Native Hermes project/ledger
tools were unavailable, so no approval database or measured usage was invented.
