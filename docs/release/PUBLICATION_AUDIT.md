# GitHub publication audit

Audit date: 2026-11-26. This report covers repository publication privacy, not
application privacy acceptance. The application contract and its remaining
platform checks are recorded separately in [the specification](../SPEC.md).

## Scope and method

The initial audit inspected 3 reachable commits and 3,925 unique reachable blobs,
plus tracked files and untracked files permitted by the current ignore rules.
Every reachable blob was scanned, including binary payloads; each payload was
read separately. Commit author/committer metadata was also inspected. No reachable
blob exceeded GitHub's 50 MiB warning threshold; the largest was approximately
3.68 MB. The repository had no configured publication remote during inspection.

Run the read-only audit again after changing files or Git references:

```sh
python3 scripts/audit_public.py
python3 scripts/audit_public.py --scope working
python3 scripts/audit_public.py --scope history
```

`--json /path/to/report.json` optionally writes finding paths, categories, counts
and content identities. Matched values are never printed or exported. Exit 1
means high-signal findings remain; exit 0 means those configured patterns did not
find unresolved matches. Review findings still require human interpretation.

## Findings and disposition

- The original reachable history contained personal home directory prefixes in
  35 actual blob versions, principally build logs and orchestration handoffs.
  Another matching blob was the intentional home-path sanitizer expression in
  `scripts/audio-trace.py`; that expression is safe to retain.
- One historical check log contained a private-network address. It should be
  replaced with a reserved documentation address in a public history.
- Provider-key signatures and private-key material were not found by the
  configured patterns. Credential-assignment matches were reviewed: they are
  synthetic test credentials, UI/code expressions and historical test-account
  reset instructions. No actual provider key or test-account password was
  identified in these matches.
- The URL user-information and email matches were the deliberate rejected-input
  fixture in `Tests/ForgetfulChatTests/ConfigModelsTests.swift`, using the reserved
  `example.com` domain. Keep the regression fixture; it is not a personal account.
- Existing commit identities used only the intended Codex/SergeyFM attribution
  and local placeholder email addresses. No personal mailbox was found in the
  inspected commit identities.

The findings above describe the initial state, not a claim that ignoring files
removes their earlier versions. `.gitignore` prevents future untracked files
from being selected; tracked files require explicit index removal, and reachable
historical content requires a history rewrite or publication of a clean repository.
The final release handoff must state which remediation was actually performed
and include a fresh audit result before GitHub upload.

## Publication policy

Keep source, tests, portable build tools, approved specification and authorization
history, requirement records, diagrams, selected screenshots, sanitized usage
exports and useful validation reports. Keep private provider settings, credentials,
local caches/builds, generated release bundles, OS metadata and raw orchestration
state outside the public index. Preserve any audit backup outside published Git
references. If historical evidence is redacted, record the transformation and
retain its original privately: old recorded hashes identify the original evidence
and must not be presented as hashes of redacted bytes.

Pattern scanning cannot prove that arbitrary prose, images, compressed files or
unrecognized credentials contain no private information. This audit does not
inspect ignored private fixtures, unrelated user files, reflogs or unreachable
Git objects. Review public screenshots visually and inspect packaged releases
through their explicit allowlist before publishing.

## Current remediation checkpoint

Current public files were redacted and a fresh working-tree scan returned exit0.
Real home prefixes became `HOSTHOME`; the original Git object store was backed
up as a private bundle outside this project. The ignore rules remove generated
checks, raw handoff state, caches, settings exports and generated icons from
future publication; two linked handoff receipts are explicit exceptions. Useful
portable evidence and its Markdown dependencies remain available.

Three newly captured screenshots were visually inspected; all visible content
and provider profiles are synthetic. Final0.2.4 package passed fresh extraction,
signature, permissions, CLI, all12 payload hashes and ZIP CRC. The signed app
executable used for screenshots is byte-identical to the final package.

Original reachable history still needs the user's selected cleanup approach.
A clean working tree does not make that history upload-safe. No GitHub remote
or upload was configured or executed. Do not publish the original refs until the
history remediation is applied and a full audit returns exit0.

## Prepared history preview

A separate ignored history preview was prepared without changing active refs.
Its full working/history scan returned exit0:1,874 files,1,881 reachable blobs,
5 commits, only reviewed fixtures and sanitizer-pattern matches. Documentation
consistency passed in its checked-out tree. Four committed data records required
redaction; other initial matches belonged to local Codex tree-snapshot refs,
which are excluded from the publication preview. Original local refs remain
private in the active repository until the user chooses the history replacement
approach. The preview is concrete and reviewable; no original refs were deleted.
