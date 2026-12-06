# Stable sidebar switch, model metadata and independent setup — 2026-12-05

Scope R-10/R-11/R-15/R-16/R-18; API-03/04, CFG-01/02, UI-06/07 and DOC-02.
User reauthorized local inference and explicitly requested a Luna subagent.
Source changes: stable Settings-footer switch, richer validated discovery metadata
and explicit model sampling-default application. The agent guide now has actual
schema examples, thinking-research steps and completed-answer acceptance criteria.

Focused66/4 and full offline532/77 checks pass; release build exits0. Opt-in live
production discovery/store/transport check passes five serial synthetic turns:
both Inkling Mini variants return221/203 once, with separate native thoughts;
Qwen returns221 (retained edge newlines are hidden normally). API metadata gives
Inkling262144 and Qwen131072 context, no thinking levels/output or sampling defaults.
No server/model settings or real user configuration were changed.

The Luna worker was given only the project policy, new guide and setup task, with
no parent findings. It independently discovered and configured chat, two images,
TTS and STT in an isolated home, and identified two guide gaps: missing full audio
schema and an output cap that exhausted reasoning before an answer. Its first
24-token request was accepted but did NOT pass completed-answer verification.
Both findings were used to improve the guide; a fresh independent retest follows.
Luna owns its separate luna-* reports and candidates; they preserve the first result.

Final package, native metadata/UI and isolated actual Inkling GUI checks follow
below. Existing full privacy/IME/microphone/minimum-OS/Intel/quarantine and
notarization limits remain separate. Only synthetic content is used for inference.


## Final checked candidate

Build **0.2.7-uat.20261205.3**, macOS26.7.1 (25G241), arm64, Swift6.4.
Focused66/4, full offline532/77, release build and package exit0. The optional
live suite is network-inert unless explicitly enabled; its separate authorized
run passes five turns across both Inkling variants and Qwen. Results:
[live-models.json](live-models.json). An initial probe compilation called a
nonexistent stopChat method; corrected to the actual stop API before inference.
The failure is retained, not counted as a product/provider defect.

Fresh extraction passes CRC/13 payload and extracted-file hashes, strict signature,
both0755 executables, required offline documents and bundled CLI example validation.
The packaged guide includes the audio builder, thinking research and adequate-budget
smoke criteria. Actual shipped skill syntax validation exits0. Its first validator
attempt lacked PyYAML; a temporary authoring-only dependency enabled validation,
with no app/package runtime dependency. [Package checks](package-validation.json),
[skill validation](skill-validation.json).
Archive SHA-256: `31ddc02f3f447df674c5448e62282fe3abe232d61362889cf5b5cc7be19d336d`.

Exact-bundle native mock check, PID25852, exits0: all six provider
rows, metadata import with explicit thinking/sampling defaults, deliberate sampling
application, model actions, Cancel and fixed Settings-footer switch pass. One GET,
no mock inference, canonical provider settings unchanged after Cancel, mode0600,
one home file, normal Quit. [Native UI record](native-ui.json).

Actual local GUI check uses an isolated copy of Luna's retest candidate, initially
curated to Qwen only. Fetch shows Inkling context262144 with output/thinking Not
reported; Add → gear → Save retains context and chat/vision metadata. The live
Inkling conversation completes once with221,203 and Russian Луна, each with a
separate native Thought area. Theme switch remains at the Settings footer.
Reload PID25913 verifies the saved model row and262144 capacity again.
[Manual UI record](manual-ui.json). Exact source metadata from this server does
not include levels; no guessed declaration or server workaround was added.

Luna's first rehearsal exposed missing audio schemas and a24-token reasoning-only
smoke. Those are preserved in [the initial report](luna-result.md). The improved
guide was reread and tested from a new template/directory: validate/import/export
all succeed and the1024-token candidate smoke returns completed setup-ok, without
an added thinking parameter. [Independent successful retest](luna-retest.md).
The candidate covers advertised chat/two image/TTS/STT roles, but image generation,
audio synthesis/transcription and physical microphone were not tested by Luna.
Thinking research remains documented with exact-revision/Off limitations; it is
not falsely emitted as API metadata or claimed to be behaviorally controlled.

Continuous verified-start process-filtered trace retains9909 sanitized
attributed rows across the mock and real GUI checks: [fs_usage.txt](fs_usage.txt).
The temporary GUI home contains only0600 config.json; original synthetic prompt
and thought canaries are absent from it. Settings writes are the explicit Save
exception. This is scoped UI/settings evidence, not full PRIV-01..06 or an OS-
retention guarantee. All owned app/mock/trace processes and temporary homes are
cleaned; real user settings and other projects/services remain untouched. Existing
privacy/IME/microphone/minimum-OS/Intel/quarantine and notarization gates stay open.
No publication. All changes remain uncommitted.


After validation, source PROGRESS/RESUME and the source HTML snapshot were refreshed
with the completion checkpoint. The already-verified versioned archive is preserved;
its setup skill already includes the exact guide that passed Luna's retest.
