# Read Replies and model options — 2026-11-29

Candidate **0.2.6-uat.20261129.1**, direct Codex work. macOS26.7.1 (25G241), arm64,
Swift6.4, selected macOS26.5 SDK. Prior releases, approval records and guide PNGs
preserved. No private settings touched, no remote publication.

Implementation: separate RAM-only Read Replies mode follows current/future LLM
answers with Speak thoughts, manual Dictate/Send and no microphone initiation;
existing Pause/Stop/navigation ownership. Every model has a visible temperature
field, unconfigured default1, existing explicit values preserved. Thinking lists
come from explicit optional model API metadata or manual add/rename/remove;
model-name guesses removed, old explicit declarations retained. All Settings
disclosures use full-row text/chevron hit targets.

Full core verification: **518 tests/75 isolated runs**, exit0 (`full-tests.log`).
Release build/package exit0. Focused35/4 rerun exit0; earlier initial failures
preserved: legacy inferred-capability fixtures (exit1), then a regression finding
that surrounding whitespace was accepted in native names (exit1). Validation now
rejects such names. Full suite includes the final Speak thoughts regression.
Fresh extraction: ZIP CRC, all10 payload hashes, strict/deep signature, executable
modes0755, staged/fresh byte equality and CLI help/template/validate pass (exit0,
`package.json`). Native trace completed successfully (exit0); details below.

Physical microphone, real-provider enforcement, historical full privacy/UI/IME,
macOS14, Intel, quarantine and notarization gates remain unclaimed. Local ad-hoc UAT.

## Native harness diagnostics

All failed native runs are retained in `gui/`, `privacy/` and the `native-trace*.log`
files. Early selectors addressed a containing view or assumed a disclosure role;
the final test uses native field semantics and clicks the visible heading text.
Custom names are entered through real focused keyboard events, not just an AX
string assignment. A diagnostic screenshot and pointer/focus JSON showed the
thinking popup still open: the inherited context-menu dismissal incorrectly
waited only for a Speak item, allowing menu tracking to suppress hover help.
The final harness explicitly cancels the level menu, clicks outside and verifies
its items are gone before hover checks.

The inherited STT-profile selection step failed after model editing. That
unchanged earlier-version case remains in its original `voice-thinking-smoke.py`
harness; the final scoped harness runs current model options followed by the
shared Add/Copy/Cancel and normal Quit transaction. No new native STT-delay or
physical microphone acceptance is claimed. Endpointing/migration tests pass in
the full suite, and earlier native STT evidence is preserved.

## Final packaged native check

Exact local bundle `release/0.2.6-uat.20261129.1/ForgetfulChat.app`, bundle ID
`fm.sergey.ForgetfulChat`, app version0.2.6, PID **15179**. LaunchServices
path/executable hash match. Active-console account; Accessibility and keyboard
posting allowed. Microphone already authorized at preflight but never requested
or used. No clipboard operation.

[Native result](gui/run-20261129T151335Z-15165/run.json): Read Replies enabled before Send, automatic answer
speech without pressing the answer speaker, correct Off/temperature1 wire,
Speak thoughts checkbox round trip, concrete native menu, Pause/Resume across
11.5 seconds, Stop and rejected late TTS, real repeated/disabled-icon bubbles
without focus change, model temperature1, physical heading-text expansion,
keyboard custom level add/rename/remove, default selector, Add/Copy/Cancel and
post-Settings hover. Normal Quit after **43.85** seconds. The result correctly
records `speaker_pressed:false` for the initial automatic reading route.

[Trace](privacy/run-20261129T151257Z-15159-01/run.json): **4182** attributed rows, tracer stopped; one unchanged
0600 synthetic settings file, zero new files/bytes or canary hits, no staged audio,
no STT requests. One chat and two TTS requests. Owned temporary home removed,
mock port closed, normal termination without forced cleanup. This is scoped
process-attributed evidence, not proof of OS/provider erasure.

One intermediate scoped run also failed a harness result-field assertion after
native Settings actions; the missing metadata field was corrected. Historical
failure records remain. The final scoped command is
`python3 scripts/read-replies-smoke.py --trace --bundle <absolute packaged bundle>`.

Guide adds two new screenshots; all9 earlier PNG hashes unchanged
([hash record](image-validation.json)). Documentation consistency, diff whitespace,
and working-tree public audit are checked separately. Existing pattern matches
are unchanged synthetic fixtures/sanitizer patterns, not new credentials.

No implementation work remains for this follow-up. All earlier release/approval
history and uncommitted project work remain preserved; no remote publication.

## Changed contracts and final checks

Core: `ThinkingSettings.swift`, `ConfigModels.swift`, `ModelDiscovery.swift` and
`ChatModels.swift`. App: `App.swift`, `ChatDetailView.swift`, `SettingsViews.swift`,
`ThinkingSettingsView.swift` and `WholeRowDisclosureStyle.swift`. Regression tests:
`LiveSpeakTests`, `ThinkingControlsTests`, `NativeThinkingLevelsTests` and
`ModelDiscoveryTests`. Native workflow: `scripts/read-replies-smoke.py`, retaining
historical harnesses unchanged. SPEC, approval archive, provider/configuration
contracts, acceptance notes, four diagram pairs, README/guide/release notes,
canonical evidence and progress/resume were updated. Other earlier authorized
uncommitted changes remain intact.

[Final command exits](checks.json), [fresh archive validation](package.json),
[documentation check](docs-final.log), [public audit](public-audit.json) and
[unchanged baseline pattern review](public-audit-review.json) all pass within
this scope. No new secret/private-path finding. Two new guide screenshots were
visually reviewed after the final native run.
