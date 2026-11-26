# Packaged PRIV-02 operator run — 2026-11-20

- Candidate: `0.1.0-uat.20261120.5`, bundle ID `fm.sergey.ForgetfulChat`.
- App binary SHA-256: `b292fe1b85ed35263d33c1f721ab41b2fbaabf18de4609012d03925f2cde14c3`.
- Environment: macOS 26.7.1 (25G241), arm64, Apple Swift 6.4.
- Harness: `scripts/privacy-check.sh --scenario priv02 --app-bundle release/0.1.0-uat.20261120.5/ForgetfulChat.app --operator-timeout 900`; exit 0.
- Temporary home and loopback-only provider fixture; no real provider credentials. Clipboard hash was unchanged.
- Trace: 2,911 process-attributed `fs_usage` rows. Monitored support and scratch application deltas were empty. The only matching attachment canaries were explicitly allowlisted synthetic attachment entries under the harness scratch directory; the app-tree scan was clean.
- Observed in the app: loopback model discovery completed; synthetic file/image URL cards appeared; both Save panels were canceled; isolated 429 and 500 responses were returned; chunked output completed; the slow response streamed for about four seconds and completed. The harness's built-in mock self-test also passed its fixture checks.
- Scope limit: this operator run did not exercise an app-facing 401 or error-echo response, an oversized asset download, or a confirmed successful asset Save. The mock self-test's 401 check is harness plumbing, not app acceptance. Therefore this is partial PRIV-02 evidence and does not close PRIV-02 or R-12.
- Evidence artifacts in this directory include `evidence.json`, `run.log`, `mock.log`, `fs_usage.txt`, canary results, pasteboard hashes, manifests, and support/scratch diffs. Pasteboard evidence records metadata only.
