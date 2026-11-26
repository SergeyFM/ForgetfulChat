# Settings and task feedback follow-up — 2026-11-24

Candidate: **0.2.2-uat.20261124.1**, macOS 26.7.1 (25G241), arm64,
Swift 6.4 with SDK 26.5 selected by the project wrapper. Direct Codex work was
explicitly authorized; no Hermes worker or delegation is claimed. Existing
uncommitted work and previous releases were preserved. No personal settings or
provider credentials were read or changed.

## Implemented

- Thought-region context-menu Speak routes the complete thought through explicit
  selected-text speech, independent of Speak thoughts. Whole-answer and automatic
  speech keep their existing checkbox policy. Native exact-selection regression
  exercises the actual menu selector, including Unicode-safe selection machinery.
- Completion sound is a synthesized 100 ms enveloped 880 Hz tone at low volume,
  with no recording, temporary file or notification. Enabled by default after 60
  active seconds; valid threshold 1–86400. A logical submission, including planner
  and serial image batch, emits one success event. FIFO waiting is excluded;
  failure, Stop, deletion and stale callbacks do not produce an event. Current
  committed sound settings apply at completion. Physical audibility/comfort was
  not operator-rated; output device, volume and mute remain OS-controlled.
- Image admission no longer uses requested dimensions as an absolute decode cap.
  Returned larger dimensions are accepted within available reserved pixels and
  the unchanged global cap. Regression sends a 64×64 request and receives a
  128×128 image; reserved-cap rejection remains covered. The user's intermittent
  live error was not reproduced; this is a demonstrated plausible failure path,
  not a claim to have identified that particular provider response.
- LLM profiles retain a shared editor with identical collapsed limit-help controls.
  No Local Qwen-specific editor exists. Presets, earlier edits and model overrides
  explain legitimate value differences; no user's configured values are copied
  over another profile. LLM, Image Generation and Audio have separate list sections.
- Complete validated JSON export/import includes every settings collection,
  default, prompt and credential. Exports are explicit private 0600 files. Import
  replaces the whole draft; Save is atomic, Cancel discards it, failed import leaves
  draft/committed settings intact. Saved settings load exactly after restart,
  preventing removed or imported-away presets from returning. Fresh defaults remain.
- Bundled ForgetfulChatConfig provides help/template/export/validate/import using
  the same validator and repository, and a configuration guide is bundled. Import
  refuses a running GUI; it makes no provider requests. CLI errors and output do
  not dump configuration. The agent workflow is documented in configuration.md.

## Validation

- Initial focused command exited 1: two new fixtures violated existing validation
  (empty audio endpoint/model and a below-minimum 1×1 request). Corrected fixtures
  use synthetic valid profiles and a 64×64 request with 128×128 output.
- Focused corrected run: exit 0, 14 tests / 4 suites. After the batch regression
  and final cancellation-timing cleanup, focused run: exit 0, 21 tests / 5 suites
  (`focused-21.log`). First full core: exit 0, 480 tests / 70 isolated runs
  (`core-480.log`). Final `sh scripts/test-core.sh`: exit 0, **481 tests / 70 isolated runs**
  (`core-final.log`), including the final source and batch/cancellation regression.
- `sh scripts/build.sh -c release`: exit 0 (`release-build.log`).
  `python3 scripts/package_release.py --version 0.2.2-uat.20261124.1`: exit 0;
  rebuild, CLI/app signing and ZIP validation included (`package.log`).
- Shipped CLI: 13 bounded subprocess checks pass (`cli.json`), including exact
  credential-bearing synthetic round-trip, private directory/file modes, invalid
  schema/range/reference/JSON rejection preserving config bytes, link/FIFO rejection
  and complete empty replacement. No host config touched.
- Native console GUI: `gui/run-20261124T082805Z-42311/run.json`, PID 42362,
  exact packaged executable hash recorded. Accessibility and event posting allowed;
  microphone already authorized but neither requested nor used. Import/export
  controls, sound enabled/60 defaults, off/90 draft edits, audio provider add/copy,
  Cancel and normal Quit pass. Sound edits were canceled: config remained unchanged.
  Whole-answer/selection menus, outside-click deselection and speech Stop/late-result
  checks pass. Clipboard untouched, so no clipboard sentinel was needed.
- Traced GUI: 4,025 app-attributed fs_usage rows, captured before launch through
  normal Quit; tracer stopped. Temporary home kept its one original settings file,
  zero new bytes/files or content-canary hits. Settings remained 0600 and unchanged;
  temp home removed and mock port closed. Trace command exited 3 because its
  historical child-evidence allowlist could not read the new directory. The actual
  child exited 0. `privacy/run-20261124T082728Z-42305-01/reconciliation.json`
  verifies the child's safe path, normal Quit, exact hash and successful outcome
  without another app run. Original wrapper status is preserved. `open/openat`
  entries are classified broadly as write-like; they are not proof of writes.
- Fresh `ditto` extraction: strict/deep signature, both executables mode 0755,
  extracted CLI help, ZIP CRC and all 12 manifest hashes pass (`package.json`).
  Archive SHA-256: 5240690a0f06c7ba967187d2f0eb93b7cb31d445b2f43a8d7a1ae2cdc7b7d3fd.
- Initial GUI invocation exited 2 because a relative bundle path was rejected;
  corrected absolute-path run exited 0. Documentation validation found one SVG
  label split at a hyphen; wrapping was corrected to preserve full visible labels.
  After canonical evidence updates, the checker rejected stale register table rows;
  those rows were synchronized with the canonical evidence without changing definitions.

- Final `python3 scripts/check_docs.py` and `git diff --check`: exit 0.
  Documentation consistency alone does not prove app behavior.

## Limits and handoff

This is a locally testable ad-hoc-signed candidate, not a public/notarized release.
Existing full privacy/UI/IME, physical microphone/Voice Mode, macOS 14, Intel,
quarantined first-launch and notarization gates remain open. Trace and synthetic
home checks cover this flow only and cannot establish OS/provider erasure.
GUI presence/draft behavior and shared transfer logic are checked; full native
Open/Save-panel import/export interaction was not separately automated. No live
provider call or subjective listening evaluation is claimed.

App/ZIP are under release/0.2.2-uat.20261124.1. The next useful operator step is to
try the candidate against the originally affected image provider and listen to a
completion tone with normal output volume. The implemented work needs no further
approval; historical release gates remain separate.
