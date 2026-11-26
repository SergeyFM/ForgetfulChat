# PRIV-05 operator note — UAT .5

- Date: 2026-11-21. Exact bundle: UAT `0.1.0-uat.20261120.5`, identifier
  `fm.sergey.ForgetfulChat`, executable SHA-256
  `b292fe1b85ed35263d33c1f721ab41b2fbaabf18de4609012d03925f2cde14c3`.
- Environment: macOS 26.7.1 (25G241), arm64, Apple Swift 6.4; isolated
  temporary home and synthetic loopback settings.
- Operator actions: force-terminated the exact test app PID while a mock chat
  request was in Receiving state, then relaunched the same bundle with the same
  temporary home and inspected its welcome screen before normal quit.
- Outcome: exit 0; 4,571 process-attributed `fs_usage` rows across both
  launches; support/scratch application deltas empty; clipboard unchanged;
  canary scan clean. Reopen showed no retained chat.
- Limits: force quit during image decoding and settings temporary-file writing
  remain untested; this run exercises streaming only.

Artifacts: `evidence.json`, `run.log`, `fs_usage.txt`, `canary-results.tsv`,
and before/after manifests in this directory.
