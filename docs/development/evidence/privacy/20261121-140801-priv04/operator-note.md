# PRIV-04 operator note — UAT .5

- Date: 2026-11-21. Exact bundle: UAT `0.1.0-uat.20261120.5`, identifier
  `fm.sergey.ForgetfulChat`, executable SHA-256
  `b292fe1b85ed35263d33c1f721ab41b2fbaabf18de4609012d03925f2cde14c3`.
- Environment: macOS 26.7.1 (25G241), arm64, Apple Swift 6.4; isolated
  temporary home and synthetic loopback settings.
- Operator actions: started two streams, chose Cancel on the quit confirmation,
  observed the app continue, then disabled the confirmation preference through
  its Settings UI and saved it. Repeated normal quit and reopened the app to
  inspect session state.
- Outcome: exit 0; 4,482 process-attributed `fs_usage` rows across the run.
  The harness verified the only support change was `config.json` (0600) under
  the 0700 app support directory; scratch contained only settings and directory
  metadata. Clipboard was unchanged and canaries were clean.
- Limits: this validates normal confirmation and no-confirmation flows; it does
  not prove the forced-termination cases in PRIV-05.

Artifacts: `evidence.json`, `run.log`, `settings-change-validation.json`,
`fs_usage.txt`, `canary-results.tsv`, and before/after manifests in this
directory.
