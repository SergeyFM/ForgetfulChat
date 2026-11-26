# Specification review closure — 2026-10-30

Historical review and approval-support record only. It describes the specification
and evidence status as of 2026-10-30; it is not the current app status. Current
behavior is in [SPEC.md](SPEC.md), with current requirement evidence in
[requirements-and-tests.md](requirements-and-tests.md) and dated reports under
[development evidence](development/evidence/). This audit is retained to preserve
the approved baseline and its review trail.

Scope: user-authorized corrections to the specification/documents and local
Qwen Builder support, not app implementation. Revision 0.2 records the user's
reaffirmation that approval was already given in the initial task description.
No historical approval date or original task text was reconstructed.

| Review item | Document correction | Implementation evidence still required |
|---|---|---|
| 1 | SPEC §§1/9: RAM-only session, explicit user saves/settings exceptions; OS/external boundary | PRIV-01..06 |
| 2 | SPEC §§5/9 and privacy.md: ephemeral networking, no restoration/logging/caches, separate settings/save capabilities | PRIV-01..06, API-05 |
| 3 | privacy.md: before/during/after tracing, canaries, all touched paths, force quit and explicit save cases | Actual tracing harness and app-run reports |
| 4 | provider-api.md: models data envelope; finish_reason at choice level; proper SSE event framing | API-03, SSE-01..06 |
| 5 | provider-api.md: eligible history, thought/error/card exclusions, prompts, limits and model capabilities | STATE-06, API-03/04 |
| 6 | SPEC §3: per-chat task state/IDs, concurrency, cancellation and late callback ownership | STATE-01..06 |
| 7 | SPEC §3.3: immutable retry snapshots, no duplicate user turn, atomic regeneration and old-result preservation | STATE-05, IMG-04 |
| 8 | provider-api.md: provider/model thought profiles, field paths, literal tags, auto/native/markers/both/off, malformed-input routing | THOUGHT-01..07 |
| 9 | provider-api.md: bounded advanced config shared by chat/image, auth/headers/paths/params/omissions/capabilities/deadlines | API-01..06, UI-06 |
| 10 | SPEC §3.5 and provider-api.md: aggregate/request/response/pixel budgets, malformed files, remote fetch policy | ATT/FILE/IMG/API limit cases |
| 11 | SPEC §8: draft Save/Cancel, validation, corrupt/new-schema config, atomic permissions, recovery and orphan settings temps | CFG-01..04 |
| 12 | SPEC §5: explicit native markdown grammar/renderer, focused feasibility prototype before feature work | MD-01..04 and macOS rendering probe |
| 13 | Four JSON/SVG diagrams regenerated with full visible labels, named output, proper write boundaries; edge labels visually corrected | Document source/label checks and raster previews completed; future app UI still unbuilt |
| 14 | Canonical requirements.json, 18 rows/weight 69; exact derived spec/register; separate acceptance and evidence columns | Documentation checker completed; app rows remain planned |
| 15 | 78 observable acceptance cases plus evidence schema, historical endpoint claims labeled accurately | Cases are plans; actual app results not fabricated |
| 16 | Endpoint auth/personal connection removed; synthetic examples/private environment variables; builder fixture instructions corrected | Public artifact scan; live secrets never copied into test outputs |
| 17 | SPEC §12 records actual user reaffirmation; builder authorization path audits prior/revised hashes and rejects stale/ambiguous authority | Installed helper tests and ledger hash/status reconciliation |
| README | Real stage/use/privacy/build/release docs, MIT SergeyFM, Codex + GPT-6.1 Sol spec credits; planned commands labeled | Actual build commands become available during implementation |

## Local agent improvements

Updated the existing qwenbuilder profile (scoped files only, previous versions
backed up): SOUL, qwen-builder-project skill and fixture reference, builder_project
ledger/registration, diagram renderer and focused tests. The workflow now calls
for cross-document checks, primary-source API contracts, state/context behavior,
privacy boundaries, resource/failure cases, feasibility probes, real evidence and
credential-safe fixtures. These instructions guide future work; they cannot
guarantee a model will never make a mistake.

The support code separates planned checks from evidence, preserves full titles,
wraps full diagram labels and accepts explicit named diagram destinations. The
approval path classifies actual unqualified user reaffirmation plus authorized
corrections, logs old/new spec hashes, rejects child/cross-project/stale authority,
and blocks implementation status when an approved spec's content hash drifts.
It does not accept generic “fix all” as approval or bypass normal submission for
unrelated scope. No prompts pretending to be a new user approval were supplied.

Use the next fresh Hermes session/normal plugin reload to pick up changed tool
schemas and hooks; an already-running Python tool handler may retain old code.
The installed handler was exercised locally through its registered interface;
no active user chat was messaged/restarted and no model/provider configuration
was changed. Inference-quality improvements across future projects are not yet
measured by these support-tool tests.

## Validation boundaries

- `python3 scripts/check_docs.py`: 18 requirements, total weight 69, 78 acceptance
  cases, source/register consistency, local targets and four full-label diagram
  pairs checked. This is documentation consistency, not app verification.
- Builder support: 16 focused tests in disposable projects cover actual approval
  classification, normal hash checks, authorized amendment audit, negative/stale/
  cross-project/worker authority, hash-drift status, full title/evidence columns,
  serialized checkpoint and visible-label/named-destination behavior.
- Updated builder skill passed the skill-creator frontmatter/instruction validator;
  its PyYAML dependency was installed only in a temporary validation directory.
- macOS Quick Look PNG previews inspected for all four diagrams; overlapping
  edge labels caught and corrected during review. Preview files are temporary,
  not release artifacts. SVG/JSON sources remain in the repository.
- Original local endpoint smoke claims remain historical, not rerun. No live
  provider request, Swift build, app test, whole-system privacy audit, release
  packaging, or notarization was performed in this document task.
- Usage export was refreshed from the existing ledger: 50 recorded calls with
  partial provider usage, rather than the stale README/CSV snapshot of 40.
  Incomplete totals remain labeled incomplete; no new Codex usage was invented.
- Codex/GPT-6.1 Sol metrics are unavailable to the Hermes usage exporter and
  remain unreported; assistance credit does not invent tokens/calls/time.

Ongoing product gates are SPEC §13. PROGRESS/DEVLOG and usage exports are written
only through builder_project. Earlier generic tool-failure entries remain
history: current writer/renderer behavior was exercised successfully, but their
original causes were not reconstructed or falsely claimed fixed.
