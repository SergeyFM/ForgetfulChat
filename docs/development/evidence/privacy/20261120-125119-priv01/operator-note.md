# Operator note — partial PRIV-01

- Date/time: 2026-11-20, 15:51–15:53 MSK.
- Candidate: UAT 0.1.0-uat.20261120.4, exact packaged bundle ID
  `fm.sergey.ForgetfulChat`, binary SHA-256
  `ebc0320f5ee86914b2aa4ed0b22992d73c2e32450598459c8f7d708686a02d00`.
- Platform: macOS 26.7.1 (25G241), arm64, Apple Swift 6.4.
- Settings: harness-seeded synthetic loopback endpoint in a private temporary
  home; no provider secret or user settings entered.
- UI actions: started from Welcome; sent `PRIVACY_CANARY_PRIV01_CHAT1` and
  `PRIVACY_CANARY_PRIV01_CHAT2` in separate chats; observed native thought,
  code, file and image cards; invoked Generate image from this reply; left
  `PRIVACY_CANARY_DRAFT_006` pending; confirmed the normal quit prompt; verified
  the reopened app showed Welcome with no chats; quit that empty instance.
- Result: harness exit 0 / complete; 2,515 PID-attributed `fs_usage` rows;
  support and scratch diffs empty; clipboard unchanged; canary search had no
  app-tree hits. The synthetic attachment fixture itself was present only as
  an allowlisted scratch test file and was not attached in the UI.
- Limitations: trace starts after PID discovery and misses earlier launch I/O;
  attachment submission was not exercised. This is partial PRIV-01 evidence,
  not full PRIV-01 or R-12 acceptance.
- Evidence hygiene: post-run review found four `fs_usage` paths using macOS'
  `/private/var/folders` alias. Those values were normalized to `TMPDIR` in the
  retained trace, and the harness now normalizes that alias automatically. The
  sanitizer change passed the later dummy-bundle self-test at
  `20261120-130147-priv01`; that self-test is not an app privacy result.

Artifacts: `evidence.json`, `run.log`, `fs_usage.txt`, `mock.log`,
`support-diff.txt`, `scratch-diff.txt`, `canary-results.tsv`, and the
pasteboard before/after digest records in this directory.
