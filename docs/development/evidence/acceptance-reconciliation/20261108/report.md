# Acceptance evidence reconciliation - UI-01..09 (2026-11-08)

> Historical evidence review. Its UI case descriptions differ from the approved acceptance matrix. Use the [current operator checklist](../../../RESUME.md#final-operator-checklist).

**Reconciled by:** coordinator (from saved evidence; no app was launched for this review)
**Date:** 2026-11-08 14:24 (MSK)
**Candidate under review:** `0.1.0-dev.20261107` build under `release/0.1.0-dev.20261107/` and the 20261102 quarantine rerun.
**Post-hoc note (15:39):** the corrected candidate `0.1.0-dev.20261108` was regenerated and passed the strict final verifier (ZIP SHA-256 46442f53e393ccb2ddd408adaa83b39744a16087dccade1f04e52dceed1fac3f; report `docs/development/evidence/staging/20261108-repair2-report.md`); the candidate-regeneration prerequisite for the operator session is satisfied.
**Method:** each matrix row is reconciled only against the evidence paths recorded in `docs/development/evidence/`. Any case whose evidence does not meet the row's required conditions is conservatively held open, and its missing evidence is listed.

## Verdict table

| Case | Matrix row summary | Verdict | Why (saved evidence, exact paths) |
|---|---|---|---|
| UI-01 | New chat appears with an editable placeholder title | **OPEN** | `20261108-gui-foundation` records a blank first window and a failed piped `open`; `20261108-png-doc-preflight` reached the window but its recorded stop was operator abandonment, not UI completion. Neither shows an actual new-chat list row with a placeholder title. |
| UI-02 | Provider dialog with the guard text "no request or generation is sent while incomplete" | **OPEN** | `20261107-doc13-workaround` logs the provider fields being pre-filled and the tab advances, but the guard text itself is not captured; `20261108-window-nudge` shows the dialog being blocked by the window nudge. No saved screenshot/text shows the guard string. |
| UI-03 | Local vendor disabled with its path and key not shown | **OPEN** | `20261107-window-investigation` describes the Privacy settings card, not the provider dialog's local-vendor row. The disabled row and the hidden path/key are not recorded. |
| UI-04 | Name edit, cancel preserves the original, conflict is detected | **OPEN** | `20261107-doc13-workaround` reaches rename (step 4.3, `[4.3] ok`) but the recorded rename target is empty/placeholder; the cancel-preserve and conflict branches are not recorded. |
| UI-05 | New chat creates an independent draft; the task belongs to the focused chat | **OPEN** | No evidence shows per-chat draft isolation. `20261108-gui-foundation` covers only the blank window. |
| UI-06 | A prefillable quick command for local history that visibly doesn't exist | **OPEN** | Not covered by any of the recorded evidence runs. |
| UI-07 | Inline image preview with metadata and a blocked open | **OPEN** | `20261108-png-doc-preflight` generated and attached a PNG but its run was abandoned before preview verification; no saved preview capture with metadata. |
| UI-08 | In-chat photo selection prompts for Photos permission | **OPEN** | `20261108-photos-dlg-diagnostic` is a harness self-test (explicitly non-acceptance). No operator-observed permission prompt from the actual app UI is recorded. |
| UI-09 | Transparent ghost icon, right-click paste, no CMD+E | **OPEN** | No saved evidence of the ghost icon rendering, the right-click paste path, or a shortcut audit excluding CMD+E. |

All 9 cases are conservatively held open pending protocol evidence; no case has a full pass, and no case has a demonstrated full fail - the UI evidence simply does not cover the required conditions.

## Consolidated operator-session plan (single session)

Prerequisite: a conformant candidate ZIP (release/0.1.0-dev.20261108 regenerated - see RESUME.md) and a designated isolated desktop or VM logged in with prepared preflight for the actual input driver and granted permissions.

One pass, in this order, recording the exact evidence per case:

1. Launch the fresh-extracted candidate (record process, host OS/build/arch).
2. UI-01: create a new chat; record the list row with the placeholder title.
3. UI-02: open the provider dialog; capture the guard text.
4. UI-03: show the local-vendor row in its disabled state; verify path/key are hidden.
5. UI-04: rename a chat, cancel a rename (original preserved), trigger a duplicate-name conflict.
6. UI-05: verify the new chat's draft is independent of the previous chat's draft.
7. UI-06: prefill a quick command for local history; record the "not present" state.
8. UI-07: attach the generated PNG; capture the inline preview with metadata; confirm open is blocked.
9. UI-08: select a photo from within the chat; record the Photos permission prompt and the operator's grant.
10. UI-09: capture the transparent ghost icon; right-click paste; audit that CMD+E is not bound.

Each step must record: the app build used, the process ID, the host OS/build/arch, the visible outcome, and cleanup/exit.

## Per-case evidence gaps (for the final operator session)

- **UI-01:** a new-chat list row with an editable placeholder title (visible outcome).
- **UI-02:** the guard text "no request or generation is sent while incomplete" (visible capture).
- **UI-03:** the local-vendor row disabled with path/key not shown (visible capture).
- **UI-04:** rename success, cancel-preserve, and conflict detection (three visible outcomes).
- **UI-05:** two chats with independent drafts (visible outcome).
- **UI-06:** a prefilled quick command showing a "not present" history (visible capture).
- **UI-07:** inline image preview with metadata; open blocked (visible capture + blocked action).
- **UI-08:** Photos permission prompt from the actual app (operator-observed, not harness).
- **UI-09:** ghost icon rendering, right-click paste, CMD+E absent (three captures/audits).

## Notes for RESUME.md

- The "Before the consolidated operator session" section should add: UI-01..09 reconciliation is recorded at `docs/development/evidence/acceptance-reconciliation/20261108/report.md`; all 9 are held open.
- The operator table's UI row should reference this report rather than listing the cases again.
- VALIDATION.md's remaining-gaps line should state UI-01..08 held open conservatively pending the final operator session.

## Summary

- **0 of 9 UI cases have protocol-complete evidence.**
- The existing GUI evidence (window foundation, PNG preflight, photos diagnostic, window nudge, doc13 workaround) covers infrastructure and individual interactions, but not the acceptance conditions as written.
- One isolated operator session with the conformant candidate can close all 9 cases in a single pass if the environment prerequisite (isolated desktop/VM + input-driver preflight + permissions) is met.
- No case is blocked on app behavior known to fail; the block is evidence-only, plus the candidate-regeneration prerequisite for the final session (satisfied 15:39 per the post-hoc note).
