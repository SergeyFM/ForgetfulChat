# PRIV-06 operator note — UAT .5, app-owned clipboard value

- Date: 2026-11-21. Exact bundle: UAT `0.1.0-uat.20261120.5`, identifier
  `fm.sergey.ForgetfulChat`, executable SHA-256
  `b292fe1b85ed35263d33c1f721ab41b2fbaabf18de4609012d03925f2cde14c3`.
- Environment: macOS 26.7.1 (25G241), arm64, Apple Swift 6.4; isolated
  temporary home and synthetic clipboard sentinel.
- Operator actions: copied a synthetic assistant response in the app and
  normally quit it.
- Outcome: exit 0; 2,466 process-attributed `fs_usage` rows. On quit the app's
  still-owned clipboard value was empty, as expected; evidence keeps only the
  before/after hashes and byte counts. Support/scratch application deltas were
  empty and canaries clean.
- Limit: no real credential or remote host was used.

Artifacts: `evidence.json`, `run.log`, `fs_usage.txt`, `canary-results.tsv`,
and before/after manifests in this directory.
