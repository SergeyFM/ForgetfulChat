# Documentation consolidation — 2026-11-26

Scope: source documentation and publication tooling for accepted local0.2.4 on
macOS26.7.1 (25G241), arm64. App source, accepted binaries and existing release
ZIP are unchanged. No new runtime, provider or privacy acceptance is claimed.

## Changes

- README installation points to the current local/GitHub release without pinning
  a version. Public usage is one dated input/output/subtotal table with included
  cache/reasoning subsets and partial-coverage limits.
- Thirteen detailed usage documents/exports were removed from the public index,
  retained locally, and ignored through `docs/usage/`. Historical evidence links
  now navigate to the public summary. Older Git versions remain subject to the
  previously pending history-cleanup choice.
- The documentation checker validates public table arithmetic without needing
  private usage files. Future release staging excludes them and rejects an
  unexpected detailed-usage directory. Existing release archives are preserved.
- The current specification consolidates released behavior; the superseded full
  specification and authorization record are preserved separately. Current
  provider/project entry points link the archived audit explicitly.
- The guide lists buttons, context menus and shortcuts across queues, images,
  speech, attachments, settings, file cards, export and session termination.
  It distinguishes the global32-pending limit, Stop scopes, Voice Mode silence
  detection/manual completion and image context-menu saving.

## Focused checks

- Python compilation of both changed tooling modules: exit0.
- Synthetic package staging/archive probe: exit0. A clean synthetic input tree
  without any usage directory copies all required public inputs and passes ZIP
  CRC. Adding `docs/usage/usage.csv` is rejected by stage validation.
- `python3 scripts/check_docs.py`: exit0,18 requirements/weight69/87 acceptance
  cases, canonical tables, diagram labels, links and public table arithmetic.
- Working-tree publication pattern audit: exit0; reviewed remaining matches are
  synthetic regression data and the deliberate home-path sanitizer expression.
- Clean-source validation is recorded in checks.json: source export has no
  docs/usage directory, yet the documentation checker must pass.
  These are documentation/publication checks; app behavior was not rerun.

Case mapping: DOC-01/02/03/04; canonical requirement R-18, publication support for
R-15. Definitions/weights/statuses and prior approvals remain preserved.
