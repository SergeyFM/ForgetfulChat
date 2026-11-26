# Operator note — packaged PRIV-01 follow-up

Date: 2026-11-20. Exact bundle: `release/0.1.0-uat.20261120.4/ForgetfulChat.app`,
bundle ID `fm.sergey.ForgetfulChat`, executable SHA-256
`ebc0320f5ee86914b2aa4ed0b22992d73c2e32450598459c8f7d708686a02d00`.
Host: macOS 26.7.1 (25G241), arm64, Apple Swift 6.4. App PIDs: 65556 and
67256; trace PIDs: 65545 and 67248; mock PID: 65486. These are the exact
processes recorded by `evidence.json`.

Command:
`sh scripts/privacy-check.sh --scenario priv01 --driver none --no-build --app-bundle release/0.1.0-uat.20261120.4/ForgetfulChat.app --operator-timeout 900`.
The harness used its private temporary home, synthetic settings targeting only
the loopback mock at `127.0.0.1:8899`, and the existing active console session.
No real provider, key, personal prompt, or personal settings were used. No OS
permission prompt appeared and no permission was changed.

Operator actions: sent `PRIVACY_CANARY_PRIV01_CHAT1` and
`PRIVACY_CANARY_PRIV01_CHAT2` as separate chats; observed native thought
disclosures, code blocks, file/image URL cards and a generated mock image from
`/imagine PRIVACY_CANARY_PRIV01_CHAT1 PRIVSCN-IMG`; left
`PRIVACY_CANARY_DRAFT_006` unsent; chose normal Quit and confirmed discard; then
verified the harness-launched reopen showed the empty Welcome screen and quit
it. A drag attempt with the synthetic attachment showed no attachment chip and
did not submit the fixture. Tagged-thought display was not confirmed.

Result: harness exit 0 / `status=complete` for the exercised operator flow, not
a complete PRIV-01 acceptance pass. Process-name-filtered `fs_usage` began
before each LaunchServices open and captured 4,078 app-attributed rows. The
support and app scratch diffs are empty; clipboard before/after byte count and
SHA-256 match; canaries had no app-tree hits. The attachment fixture itself is
allowlisted in scratch and was not submitted. Seven RW opens targeted only
`/dev/dtracehelper` and the sanitized TMPDIR root; no write/create/rename/unlink
operations were observed. The trace contains no `/Users/` or runtime temp path.
No explicit Save or force-quit case was exercised. OS swap/diagnostics and
provider-side retention remain outside this trace.

Artifacts: `evidence.json`, `fs_usage.txt`, `canary-results.tsv`,
`support-diff.txt`, `scratch-diff.txt`, `pasteboard-before.txt`,
`pasteboard-after.txt`, `mock.log`, and `run.log` in this directory. PRIV-01
and R-12 remain in progress.
