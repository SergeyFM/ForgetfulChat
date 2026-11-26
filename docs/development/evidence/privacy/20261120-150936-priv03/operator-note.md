# PRIV-03 operator note — UAT .5

- Date: 2026-11-20. Exact bundle: UAT `0.1.0-uat.20261120.5`, identifier
  `fm.sergey.ForgetfulChat`, executable SHA-256
  `b292fe1b85ed35263d33c1f721ab41b2fbaabf18de4609012d03925f2cde14c3`.
- Environment: macOS 26.7.1 (25G241), arm64, Apple Swift 6.4; isolated
  temporary home, synthetic loopback settings, and synthetic output targets.
- Operator actions: saved the synthetic settings; saved a generated image and
  a downloaded text file through explicit Save panels; tested replacement and
  canceled the overwrite confirmation. No personal data or provider credential
  was entered.
- Outcome: exit 0; 3,051 process-attributed `fs_usage` rows. The expected
  settings and explicitly saved outputs were the only support/scratch changes;
  the settings file and saved outputs were mode 0600. Clipboard was unchanged.
  Output metadata and contents are recorded only in the synthetic test
  directory and manifest.
- Limit: an unwritable or otherwise failed Save target was not tested.

Artifacts: `evidence.json`, `run.log`, `fs_usage.txt`, `mock.log`,
`canary-results.tsv`, and before/after manifests in this directory.
