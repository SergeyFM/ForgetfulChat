# Staged candidate evidence — 0.1.0-dev.20261110

Date: 2026-11-10 (MSK, UTC+03:00)\
Checked baseline: `main` at `b3026b809fcacf5af441bae997b1977b452f9809`; the worktree was dirty. This identifies the supplied staging baseline, not a claim that the candidate came from a clean tree.\
Candidate: `release/0.1.0-dev.20261110/ForgetfulChat.app`; bundle ID `com.sergeyfm.ForgetfulChat`; executable `ForgetfulChatApp`.\
Host/toolchain: Mac Studio M2 Ultra, 64 GB; macOS 26.7.1 (25G241), arm64; Apple Swift 6.4 via `scripts/toolchain.sh`; Python 3.9.6; active console account; Command Line Tools active (Xcode not required). These readiness details were established in the staging handoff.\

This is a stage-evidence update to the earlier `report.md`, which records the pre-staging state. It does not claim overall release readiness.

## Acceptance results

| Case | Requirement mapping | Expected | Actual | Evidence |
|---|---|---|---|---|
| DOC-01 | R-18 | `python3 scripts/check_docs.py` exits 0. | **PASS**, exit 0 before staging; the first run after this report was created also exited 0 (check `20261110-210524-python3-5b5b669d`). | Pre-stage: `docs/development/checks/20261110-201110-python3-7f16cb0b.json` / `.log`. Post-report: `docs/development/checks/20261110-210524-python3-5b5b669d.json` / `.log`. Command: `python3 scripts/check_docs.py`. |
| REL-01 | R-01, R-16 | Full core suite and normal release package build pass; staged app signature verifies; LaunchServices app remains live for at least 5 s, then graceful quit exits normally without an attributable crash report. | **PASS on this host for this candidate.** Core suite: 268 tests, exit 0. Normal package build: exit 0. Candidate verifier: exit 0, including packaged-bundle deep/strict signature verification. Launch smoke: LaunchServices `open` exit 0; six timestamped PID samples span 5.100 s; AppleScript quit exit 0; kqueue observed normal process exit status 0; app-named crash-report metadata state unchanged. | Core: `docs/development/checks/20261110-193203-sh-8918a038.json` / `.log`. Package: `docs/development/checks/20261110-201150-python3-57b7439a.json` / `.log`. Verifier: `docs/development/checks/20261110-201741-python3-41ab46c2.json` / `.log`. Smoke: `docs/development/checks/20261110-210405-python3-b3ea77c9.json` / `.log`. |
| REL-02 | R-15 | Allowlisted package, payload/mode and checksums verified; no private fixture or unwanted metadata in the release ZIP. | **PASS** in candidate verification. Nine manifest rows recomputed; strict allowlist, executable mode, fresh external-scratch extraction, and privacy scan of 18 payloads passed. ZIP SHA-256: `d84cb9cd24b3cd500a91ec96e5a357f45b76ae74358e8d6464fbfe4f943f7cd3`. | `release/0.1.0-dev.20261110/ForgetfulChat-0.1.0-dev.20261110-arm64.zip`; verifier record above. |
| REL-03 | R-15 | Fresh extracted app signature and launch/quit smoke verified; tested OS and architecture stated, with minimum/current supported OS coverage. | **PARTIAL.** Fresh extraction and extracted-bundle signature passed in the verifier. This LaunchServices smoke exercised the staged bundle and passed on macOS 26.7.1 arm64. The extracted bundle was not separately launched, and the minimum supported macOS 14 environment was not tested; Intel is not claimed. | Verifier and smoke records above; host listed above. |

## Launch smoke transcript

Fixture: `scripts/fixtures/gui-smoke-settings.json`, copied to the isolated temporary home at `TEST_HOME/Library/Application Support/ForgetfulChat/config.json`; copied-fixture SHA-256 `adf3f968217e45822ce8a77eff48bdd1340fb225f655f6dbc787861656adefee`. No real conversation, credential, or user settings were used. The temporary home path is intentionally redacted.

The evidence driver used these commands (with `TEST_HOME` substituted for the temporary path):

```text
/usr/bin/open -n --env HOME=TEST_HOME --env CFFIXED_USER_HOME=TEST_HOME release/0.1.0-dev.20261110/ForgetfulChat.app
exit 0; stdout=''; stderr=''

ps -axo pid=,command=
exit 0; exactly one staged executable match: PID 68475

ps -p 68475 -o stat=   # repeated six times, one-second intervals
```

Timestamped liveness observations (each `ps` exit 0):

```text
2026-11-10T21:04:06.015+03:00 PID 68475 ALIVE=True STAT=R
2026-11-10T21:04:07.028+03:00 PID 68475 ALIVE=True STAT=S
2026-11-10T21:04:08.042+03:00 PID 68475 ALIVE=True STAT=S
2026-11-10T21:04:09.057+03:00 PID 68475 ALIVE=True STAT=S
2026-11-10T21:04:10.080+03:00 PID 68475 ALIVE=True STAT=S
2026-11-10T21:04:11.101+03:00 PID 68475 ALIVE=True STAT=S
Observed interval: 5.100 seconds.
```

Graceful quit and observed termination:

```text
/usr/bin/osascript -e 'tell application id "com.sergeyfm.ForgetfulChat" to quit'
exit 0; stdout=''; stderr=''

kqueue EVFILT_PROC NOTE_EXIT | NOTE_EXITSTATUS observer:
flags=32821; fflags=2214592512; raw wait status=0
process exit kind=normal; process exit status=0
```

Crash-state comparison enumerated app-named `.crash`, `.ips`, `.hang`, and `.spin` report metadata only; no report contents were opened. Before: `[0, 0]` matching entries in the user and test-home DiagnosticReports locations. After: `[0, 0]`; changed: `False`. Temporary-home cleanup exited 0 and `EXISTS_AFTER=False`.

## Artifact and supporting commands

| Command | Actual exit | Record / artifact |
|---|---:|---|
| `python3 scripts/check_docs.py` (pre-stage DOC-01) | 0 | `docs/development/checks/20261110-201110-python3-7f16cb0b.json` / `.log` |
| `sh scripts/test-core.sh` | 0 | 268 tests; `docs/development/checks/20261110-193203-sh-8918a038.json` / `.log` |
| `python3 scripts/package_release.py --version 0.1.0-dev.20261110` (normal build) | 0 | `docs/development/checks/20261110-201150-python3-57b7439a.json` / `.log`; produced the ZIP listed above |
| `python3 docs/development/evidence/staging/verify_candidate.py` | 0 | `docs/development/checks/20261110-201741-python3-41ab46c2.json` / `.log`; ZIP digest and fresh extraction verified |
| Launch smoke evidence driver (`python3 -c`, recorded in check artifact) | 0 | `docs/development/checks/20261110-210405-python3-b3ea77c9.json` / `.log`; transcript above |

## Limits and next actions

- REL-01 and REL-02 are green for the scoped candidate and tested host; this is not a release-readiness decision or a claim that all app acceptance is complete.
- REL-03 remains partial until the extracted app is separately smoke-tested and supported minimum-macOS coverage is run. Do not claim Intel coverage.
- REL-04 quarantined-download / first-launch / trusted “Open Anyway” workflow is operator-only and remains unverified here. No Gatekeeper-wide setting was changed and no notarization is claimed.
- Next: complete operator-led REL-04 without disabling Gatekeeper; run the applicable extracted-app and minimum-supported-macOS coverage; then reconcile overall release-gate status. Preserve earlier reports as historical evidence.
