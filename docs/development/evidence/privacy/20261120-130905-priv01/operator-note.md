# Operator note — incomplete startup-trace run

- Date/time: 2026-11-20, 16:09–16:11 MSK.
- Candidate: UAT 0.1.0-uat.20261120.4, exact packaged bundle ID
  `fm.sergey.ForgetfulChat`, executable SHA-256
  `ebc0320f5ee86914b2aa4ed0b22992d73c2e32450598459c8f7d708686a02d00`.
- Platform: macOS 26.7.1 (25G241), arm64.
- Settings and input: synthetic loopback fixture in the private test home; two
  synthetic chats, generated mock image, and an unsent draft. Clipboard stayed
  unchanged. The attachment fixture was not attached; Finder drag did not add
  an attachment chip.
- Trace: the pre-launch command-name-filtered capture recorded 3,874 rows across
  the exercised app process. Support and scratch diffs were empty; canary scan
  found no unexpected app-tree content.
- Outcome: after normal quit, the harness detected a live same-named app process
  before the empty-session relaunch and correctly refused to start a second test
  instance. Run exit 2 / incomplete; this is not a PRIV-01 pass.
- Follow-up: avoid requesting another AX snapshot from the app binding after
  sending Quit; wait for the harness to report that its empty-session relaunch is
  ready, then attach the UI binding to that already-running process. This
  distinguishes CUA-triggered app reopening from the harness-controlled launch.

Artifacts: `evidence.json`, `run.log`, `fs_usage.txt`, `mock.log`, directory
manifests/diffs, canary results and pasteboard digests in this directory.
