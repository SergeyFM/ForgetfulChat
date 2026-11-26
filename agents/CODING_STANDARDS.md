# Coding standards

Version: 1.2.1
Author: SergeyFM. License: MIT.

Apply these language-agnostic rules to original code and delegated work alongside
AGENTS.md and the specification. Explicit user decisions and project requirements
take precedence; report consequential conflicts without weakening contracts.
Keep this project copy portable and versioned; preserve its customizations when
updating templates.

## 1. Understand and prove the change

Read relevant specifications, code, interfaces and tests. Identify observable
acceptance, allowed files and constraints; preserve unrelated changes and valid
partial work. Resolve material ambiguity, making routine in-scope choices yourself.
Inspect the actual compiler/runtime, SDKs and dependencies; build a minimal real
target before expanding. Verify uncertain APIs against primary documentation and
the installed version. Use executable probes for risky assumptions and shared
interfaces before dependent parallel work. Parsing, manifests and file existence
do not prove compilation or behavior. Never add a dummy entry point to conceal
an unfinished app or force compatibility with unsafe casts; report the blocker.

## 2. Design, contracts and ownership

Use clear names, cohesive modules and explicit dependencies. Choose the simplest
contract-satisfying design; avoid speculative abstractions, premature generality
and unrelated refactoring. Separate pure transformations from network/files/UI
where useful for clarity and testing. Remove dead code and abandoned workarounds.

Define inputs, outputs, units, optional values, errors, side effects, ownership,
state/terminal transitions and cancellation of late results. Capture stable
request inputs when settings may change; retry preserves logical inputs and
changed settings require explicit selection. Resolve effective defaults/overrides
consistently in UI and execution. Give concurrent workers disjoint files, review
integration against shared interfaces, and forbid every writer—including the
coordinator—from editing another active worker's files. Finish/stop and reconcile
ownership first.

## 3. Boundaries and resources

Validate external input and loaded settings semantically, beyond decoding: ranges,
unique identities, references and schema. Preserve type distinctions, encoding,
ordering and missing/empty/invalid/incomplete states. Check numeric conversions,
increments and overflow, including numeric-looking user labels; never silently
wrap, truncate or reinterpret. Streaming must tolerate arbitrary chunk boundaries,
partial delimiters and multibyte characters. Reject unsupported behavior honestly.

Bound input, buffers, recursion, concurrency, deadlines and retries; enforce limits
while receiving, before unbounded allocation. Keep failures actionable and valid
partial results when required. Do not swallow errors, invent completion or retry
indefinitely; inspect repeated failures and change approach. Await a worker's
bounded background work before it returns. Cover cancellation before admission,
during work and at completion; resume/finish/release exactly once. Re-arm waits
when deadline regimes change. Probe eager/lazy execution rather than trusting a
comment. Configured capacity does not establish measured memory/latency stability.

## 4. Paths, dependencies and privacy

Resolve the real project root; use project-relative destinations in declared build
targets and inspect paths before handoff. Never recreate home/project segments
inside the workspace or bypass guards with another tool. Use justified compatible
dependencies and record versions. Check external file kinds; use safe nonblocking
opens where nonregular objects or races could otherwise block reads. Keep secrets,
personal data and private endpoints out of code, fixtures, logs and releases.
Honor explicit persistence boundaries, including settings and user-requested saves.

## 5. Document code for people

Each original module/file starts with its purpose, responsibilities and place in
the app. Describe every named class, struct, interface, protocol, enum or equivalent:
what it represents, owns and constrains. Every named function or method has a
brief purpose/behavior description, including test functions. Use normal language
documentation comments; one sentence suffices for simple code. Explain parameters,
results, errors and side effects when not obvious.

Explain non-obvious logic nearby: approach, assumptions, invariants, decisions,
boundaries, algorithms, transformations, concurrency, cancellation and recovery.
Document compatibility/workaround tradeoffs and removal conditions. Explain why,
not a paraphrase of statements. Keep comments concise, factual and synchronized;
never describe unfinished behavior as implemented. Describe generated/vendor code
at its source/generation boundary rather than hand-editing it. Add useful missing
descriptions when substantively changing existing code; avoid unrelated churn.

## 6. Verify proportionally

Use focused unit, build and static checks during development. Test observable
contracts, meaningful boundaries and failures; add focused regression evidence for
repairs where practical. Avoid implementation-mirroring tests, inflated counts
and arbitrary coverage quotas. Check interactions early only for the current work;
reserve broad integration/end-to-end/regression for final validation. Never weaken
requirements or assertions for a pass.

Accept arbitrary stream callback chunking; use controlled clocks/synchronization
for deadline logic. Separate fixture defects from product defects. Use the project's
check wrapper and preserve its actual exit code; filters, pipelines and a final
successful echo must not mask failure. Derive assertions from effective limits,
including the smallest applicable cap, rather than defaults.

## 7. Review, handoff and evidence

Inspect code/diff, comments, paths, dependencies and cleanup. Verify worker reports
against actual files and outputs. Save a compact handoff on disk: owned/changed
files, actual commands/exit codes, evidence, blockers and next action. After
interruption/compression, reconcile native worker status and saved handoffs before
editing or redispatching. Old summaries cannot prove live work or an overwrite.

Record actual results and limitations; distinguish planned, implemented, compiled,
tested and released. Keep specifications, interfaces and checkpoints current after
meaningful cycles. Never invent tests or usage metrics. Release requires applicable
final acceptance and packaged-artifact validation, excluding credentials, private
files and unwanted platform metadata.

## Completion checklist

- Agreed behavior and failure cases are implemented within scope.
- Modules, types and functions have descriptions; complex logic is explained and
  comments match behavior.
- Affected build/static checks and focused tests pass, or failures/limits are
  explicit; no false completion.
- Paths, dependencies, ownership, privacy and resource limits were reviewed.
- Temporary/unrelated artifacts are excluded; spec, evidence and checkpoint agree.
