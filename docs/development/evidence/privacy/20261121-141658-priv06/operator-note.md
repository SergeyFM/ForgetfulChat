# PRIV-06 operator note — UAT .5, external clipboard value

- Date: 2026-11-21. Exact bundle: UAT `0.1.0-uat.20261120.5`, identifier
  `fm.sergey.ForgetfulChat`, executable SHA-256
  `b292fe1b85ed35263d33c1f721ab41b2fbaabf18de4609012d03925f2cde14c3`.
- Environment: macOS 26.7.1 (25G241), arm64, Apple Swift 6.4; isolated
  temporary home, synthetic settings and disposable clipboard sentinel.
- Operator actions: copied synthetic app text, replaced it with a different
  synthetic external sentinel, explicitly opened a loopback file URL card in
  Chrome, then quit the app.
- Outcome: exit 0; 2,562 process-attributed `fs_usage` rows. The newer external
  clipboard value remained after quit; clipboard evidence stores only hashes
  and byte counts. The mock recorded the explicit browser `GET` only; support
  and scratch application deltas were empty and canaries clean.
- Limit: no real credential was configured, so forwarding to an external asset
  host was not exercised.

Artifacts: `evidence.json`, `run.log`, `fs_usage.txt`, `mock.log`,
`canary-results.tsv`, and before/after manifests in this directory.
