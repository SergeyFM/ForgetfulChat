# PRIV-02 focused error-echo operator note — UAT .5

- Date: 2026-11-21. Exact bundle: UAT `0.1.0-uat.20261120.5`, identifier
  `fm.sergey.ForgetfulChat`, executable SHA-256
  `b292fe1b85ed35263d33c1f721ab41b2fbaabf18de4609012d03925f2cde14c3`.
- Environment: macOS 26.7.1 (25G241), arm64, Apple Swift 6.4; isolated
  temporary home and synthetic loopback settings.
- Operator action: sent `PRIVACY_CANARY_INLINE_ERROR_009 PRIVSCN-ECHO` in the
  app. The UI reported `HTTP 500: synthetic-echo` with the echoed canary
  redacted in the accessibility capture. The app was then normally quit.
- Outcome: exit 0; 3,607 process-attributed `fs_usage` rows; support/scratch
  application deltas empty; clipboard unchanged; app-tree canary scan clean.
- Limit: the UI capture redacts the synthetic token and the mock log deliberately
  omits request/response bodies. This run confirms the error-echo path was
  exercised, but does not preserve the literal echoed text for later inspection.

Artifacts: `evidence.json`, `run.log`, `fs_usage.txt`, `mock.log`,
`canary-results.tsv`, and before/after manifests in this directory.
