# Maintenance review — 2026-11-02

Author: SergeyFM. License: MIT. Assistance: Codex / GPT-6.1 Sol and gpt-6-luna
workers, alongside the existing Hermes/QwenBuilder project history.

The existing core architecture was retained. Work focused on complete user
workflows, resource ownership and reliable coordination, with no provider secrets
or personal endpoints in artifacts. The approved SPEC and its canonical IDs,
titles, weights and acceptance plans were not changed.

## Corrections

Settings Add no longer resets the draft; ordinary chat uses committed settings.
Send admission failures are visible, and attachment-only drafts are accepted.
Window close/Quit share confirmation; the app has one main window. Existing
core operations now have UI controls, provider tests and appearance settings.
File-card parsing is bounded and lazy; Save materialization and image decoding
run off-main, with reserved memory and explicit native destination approval.

The memory ledger covers retained text/snapshots/attachments/images and active
peaks. Image retained accounting includes RGBA pixels, and peak shrink/transfer
is atomic before store reconciliation. Reset/deletion/end release content. This
is conservative payload accounting, not measured allocator/ImageIO/OS RSS.
The approved asset/download/decode cap is 32 MiB, separate from the 10 MiB request
cap; the 48 MiB image JSON cap covers base64 expansion.

The selected CLT SDK lacked SwiftUI StateMacro. A clean typecheck proved the
installed fallback SDK works with the selected compiler; wrappers detect this
case and retain explicit SDKROOT/cache overrides. No toolchains were installed.
The package uses host architecture, ad-hoc signing and an allowlisted clean ZIP.

## QwenBuilder

Version 1.6.0 supplies deterministic assignment metadata, direct tool visibility,
native worker observations, explicit resolved scopes and compact current state.
Repeated failed/read calls produce recovery hints; finish-up permits small known
repairs. Evidence appends preserve history automatically. Background self-editing
is disabled; useful lessons were reconciled into maintained/runtime instructions.
The unsupported JSON-key-order claim was removed. Current project goals were
not resumed or reset; new goals use a 60-turn default.

Startup calibration uses existing native authentication. Approximately 8K-input
three-sample baselines and small availability checks retain actual tokens, cache/
reasoning subsets and client latency. Pure prefill speed remains unavailable.
Both native routes passed at 18:19 MSK after earlier Codex Luna workers hit their
usage limit; their partial work was preserved and the remaining work completed
in the main Codex session. Failed/unreported call usage is not invented.

Persistent cloud outage: native retries then at most two extra bounded retries;
auth/quota/config denial stops retries. Notify/log once, settle worker ownership
and use main Qwen sequentially, never local children. Recheck at a clean boundary
after cooldown; both routes unavailable requires checkpoint/pause.

## Evidence and release boundary

Full suite: 250 tests/21 suites, exit 0. Release build, signed package, clean ZIP,
fresh extraction and LaunchServices five-second liveness/normal termination passed.
Evidence: docs/development/checks/20261102-181818-sh-187720b4.log, docs/development/checks/20261102-181821-sh-f54ec42a.log, docs/development/checks/20261102-183505-python3-8a6507a6.log, docs/development/checks/20261102-183543-xcrun-fce804bb.log.

Final GUI/accessibility/privacy tracing, macOS 14 runtime and quarantined launch
acceptance remain separate release gates. No publishing or backend restart was
performed. Development artifacts are under release/0.1.0-dev.20261102/.
Measured external maintenance tokens are imported through native accounting and
listed in docs/usage/maintenance-2026-11-02.csv; wall elapsed includes waits and
parallel work. Unavailable API duration stays unavailable.

The final package strips debug symbols before signing and was checked for personal
build paths, metadata, signature, CRC and fresh extracted LaunchServices behavior.
