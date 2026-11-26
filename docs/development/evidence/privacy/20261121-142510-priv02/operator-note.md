# PRIV-02 operator note — UAT .5

- Date: 2026-11-21. Exact bundle: UAT `0.1.0-uat.20261120.5`, identifier
  `fm.sergey.ForgetfulChat`, executable SHA-256
  `b292fe1b85ed35263d33c1f721ab41b2fbaabf18de4609012d03925f2cde14c3`.
- Environment: macOS 26.7.1 (25G241), arm64, Apple Swift 6.4; isolated
  temporary home, synthetic loopback settings, no provider credential.
- Operator actions: used the loopback endpoint for discovery; sent the isolated
  synthetic 429, 401 and 500 turns, then chunked and slow stream turns; opened
  both oversized URL cards and selected Save to the designated test directory.
  The 33 MiB content-length and chunked responses were both rejected by the
  app's 32 MiB download limit. The mock recorded only requests and response
  hashes/sizes.
- Outcome: exit 0; 2,630 process-attributed `fs_usage` rows. Support and scratch
  application deltas were empty; clipboard was unchanged; the app-tree canary
  scan was clean with the explicitly submitted attachment allowlisted in
  scratch. The UI displayed an HTTP 500 error for the echo selector; the
  accessibility output redacted its synthetic canary, so the literal echo was
  not retained as a shared artifact.
- Limits: successful asset Save is not covered here. The separate focused echo
  rerun is in [the 14:27 evidence](../20261121-142711-priv02/).

Artifacts: `evidence.json`, `run.log`, `fs_usage.txt`, `mock.log`,
`canary-results.tsv`, and before/after manifests in this directory.
