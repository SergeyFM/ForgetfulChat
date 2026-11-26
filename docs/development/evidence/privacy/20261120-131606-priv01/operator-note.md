# Operator note — packaged PRIV-01 smoke

- Date/time: 2026-11-20, 16:16–16:17 MSK.
- Candidate: UAT 0.1.0-uat.20261120.4, exact packaged bundle ID
  `fm.sergey.ForgetfulChat`, executable SHA-256
  `ebc0320f5ee86914b2aa4ed0b22992d73c2e32450598459c8f7d708686a02d00`.
- Platform: macOS 26.7.1 (25G241), arm64, Apple Swift 6.4.
- Settings/input: synthetic loopback settings in the private temporary home;
  two synthetic chat prompts, a mock image-generation action, and an unsent
  draft. No real provider secret was entered. Clipboard stayed unchanged.
- UI outcome: native thought and code/file/image cards were visible; image
  generation completed. Normal quit discarded the pending draft. The harness
  reopened to Welcome with no chats, then the empty instance was quit. No
  attachment was attached, and tagged-thought display was not verified in this
  run.
- Trace/outcome: harness exit 0 / workflow complete. Process-name-filtered
  `fs_usage` started before each LaunchServices open and recorded 4,691 rows;
  no create/write/rename/unlink calls were observed. Seven opens had RW flags:
  five targeted `/dev/dtracehelper`, and two targeted the sanitized TMPDIR root;
  no content write followed. Support/scratch diffs were empty, and canary scans
  had no app-tree hits; the unused attachment fixture was an allowlisted scratch
  file.
- Limitations: this is partial PRIV-01 evidence. Attachment submission and
  tagged-thought display remain unverified in this run. It does not complete
  R-12, which still requires the other privacy cases and explicit save/cancel,
  force-quit and OS-visible checks.

Artifacts: `evidence.json`, `run.log`, `fs_usage.txt`, `mock.log`, directory
manifests/diffs, canary results and pasteboard digests in this directory.
