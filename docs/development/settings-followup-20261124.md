# Requested settings and interaction follow-up — 2026-11-24

Status: direct Codex implementation authorized by the user after this initial
handoff. The user explicitly limits QwenBuilder policy to necessary project
requirements; its coordinator/delegation workflow does not apply here. All seven
requests are implemented; validation and candidate evidence are being recorded in
`evidence/settings-followup-20261124/report.md`. Existing changes are preserved.

## Requested behavior

- Explicit context-menu Speak on thoughts reads those thoughts regardless of the
  per-chat Speak thoughts preference; automatic answer speech keeps its preference.
- Add a short unobtrusive completion sound, an enabled setting, and a duration
  threshold in seconds (default 60). Define completion/cancellation semantics and
  capture the relevant setting consistently for active work.
- Investigate intermittent generated-image oversized errors. Preserve bounded RAM
  decoding and distinguish source dimensions, encoded-byte caps and available
  session admission. Add regression coverage for any demonstrated defect.
- Unify editors for providers of each kind. Investigate why Local Qwen displays
  extra text; preserve intentional configured values while standardizing controls.
- Export complete settings and import by validated atomic replacement. Malformed
  imports must leave current configuration intact. Explicit export can include
  credentials and must make that fact clear.
- Provide a discoverable, documented machine-readable configuration workflow for
  agents, preferably using the same import/export format and validation. Include
  a synthetic example and document config location, schema, replacement, credentials,
  and whether the app must be closed for any direct-file workflow.
- Give image-generation profiles their own Settings category alongside the existing
  provider categories.

## Initial source pointers

AudioController.swift owns manual speech. ConfigModels.swift and SettingsStore.swift
own settings data/drafts. SettingsViews.swift owns the main provider editors.
Core/LocalProviderPresets.swift defines Local Qwen. Core/ImageDecoding.swift emits
“The generated image is too large to display.” These are search pointers, not
confirmed root causes.

## Workflow prerequisite

Read agents/CODING_STANDARDS.md and the QwenBuilder skill/profile. The required
builder_project, delegate_task and builder_worker tools are absent from this
Codex session. The QwenBuilder SOUL.md assigns coding, diagnosis, checks and release
preparation to Luna. No worker was launched. The user subsequently authorized direct Codex work, so no Hermes tool
prerequisite remains. Preserve the approved SPEC baseline and all existing changes.

After implementation, update existing requirement IDs and relevant spec/acceptance/
privacy evidence, run python3 scripts/check_docs.py, sh scripts/test-core.sh and
sh scripts/build.sh -c release, retaining actual exits. GUI validation must use
the active console, synthetic settings and a temporary app home. No release or
packaged artifact is claimed by this handoff.
