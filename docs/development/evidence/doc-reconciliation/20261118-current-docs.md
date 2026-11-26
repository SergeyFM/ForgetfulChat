# Current documentation reconciliation — 2026-11-18

Checked snapshot: UAT build 0.1.0-uat.20261118.8, macOS 26.7.1 (25G241),
arm64. The app behavior was not executed or privacy-tested for this document
update.

- Consolidated the current product, UI, data, provider-wire, settings, privacy
  boundary and release behavior into SPEC.md §§1–11. Retained the approval audit
  and dated authorization/amendment history.
- Updated README, provider-contract index, acceptance status, privacy procedure,
  current restart note, implementation map, and the architecture/data-model
  diagrams to match the current app and evidence.
- Removed the superseded docs/core-implementation.md handoff and historical
  docs/testing/llm-endpoint.md fixture; current contracts are in SPEC.md and
  dated app evidence remains under docs/development/evidence/.
- Refreshed R-15/R-16 scoped evidence. R-18 records the documentation-check
  result separately from app behavior and privacy acceptance.
- Source edits were limited to contract comments pointing at SPEC §7; no
  executable logic changed. No Swift tests, build, GUI run or privacy scenario
  was run as part of this documentation update.

The final `python3 scripts/check_docs.py` result is recorded in the adjacent
`20261118-check-docs.log`.
