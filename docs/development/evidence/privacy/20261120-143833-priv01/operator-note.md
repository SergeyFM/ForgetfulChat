# Operator note — packaged PRIV-01 follow-up

## Candidate and environment

- Candidate: `0.1.0-uat.20261120.5`
- Bundle ID: `fm.sergey.ForgetfulChat`
- Release executable SHA-256: `b292fe1b85ed35263d33c1f721ab41b2fbaabf18de4609012d03925f2cde14c3`
- Host: macOS 26.7.1 (25G241), arm64, Apple Swift 6.4
- Harness: `scripts/privacy-check.sh --scenario priv01 --app-bundle release/0.1.0-uat.20261120.5/ForgetfulChat.app --operator-timeout 900`
- Harness result: exit 0, `status=complete`
- App PIDs: 79773 for the initial session, 80844 for the empty-session reopen
- Trace PIDs: 79762 and 80836

## Actions and observed result

The harness seeded only synthetic loopback provider settings in its temporary
home. In separate chats, the operator sent the two PRIV-01 markers and observed
the native thought disclosure, code block, file and image URL cards. Image
generation succeeded from selected text containing the chat-one marker and
`PRIVSCN-IMG`. A synthetic unsent draft remained in the composer until the app's
normal Quit confirmation discarded the session. The harness relaunched the same
bundle; the welcome screen showed no chats or draft, and the verification
instance was quit normally.

The synthetic attachment was not submitted. Finder-to-app drag did not produce
an attachment chip in the operator UI. The native thought was visible, but
tagged-thought display was not confirmed. These cases remain open.

## Evidence

- `fs_usage.txt` contains 3,982 process-attributed rows from before both
  LaunchServices opens through both exits. The seven RW opens were limited to
  `/dev/dtracehelper` and the sanitized temporary root; no write, rename,
  unlink, create, or truncate operations were observed.
- `support-diff.txt` and `scratch-diff.txt` report `EMPTY`;
  `pasteboard-after.txt` reports unchanged.
- `canary-results.tsv` reports a clean app-tree scan. The synthetic attachment
  fixture itself is allowlisted in the harness scratch directory.
- `evidence.json`, `run.log` and the trace retain the exact build, OS, process
  IDs, exit and harness result.

An earlier attempt at 14:30 UTC ended incomplete (exit 2): a post-quit
accessibility query reopened the candidate before the harness startup check.
That run is retained at `20261120-143003-priv01/` and is not counted as a pass.
The 14:38 UTC rerun above completed; the operator stopped querying the app
after the empty-session verification.

This is a completed harness run with partial PRIV-01 UI coverage. It does not
close PRIV-01 or R-12, and the trace does not establish OS-level or remote
provider erasure.
