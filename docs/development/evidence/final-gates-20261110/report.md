# Final gates — 0.1.0-dev.20261110

Date: 2026-11-10 (MSK, UTC+03:00)\
Checked revision: `b3026b809fcacf5af441bae997b1977b452f9809`\
Source identity: SHA-256 `53ddabb8170b24645f6d2fc696a59f55146b2248efd14c970b697d9e98a02cc9` of `git diff --binary HEAD` (worktree was dirty; this is the tracked diff identity, not a release-bundle hash).\
Build identity: no versioned release build was produced; release build was gated off after core regression failed.\
Host: macOS 26.7.1 (25G241), Darwin arm64; Apple Swift 6.4 (`swift-driver` 1.168.6); Python 3.9.6.

## Results

| Case | Requirement IDs | Expected | Actual | Evidence / artifact |
|---|---|---|---|---|
| DOC-01 | R-18 | `python3 scripts/check_docs.py` exits 0 and the documentation consistency checks pass. | **PASS**, exit 0. 18 requirements, weight 69, 78 acceptance cases, four diagram source/label pairs, local links and measured usage views passed. The checker explicitly does not establish app behavior or privacy verification. | `docs/development/checks/20261110-184337-python3-e618d641.json` and `.log` (before this report); rerun after the report was created: `docs/development/checks/20261110-184652-python3-a39d1ba5.json` and `.log`. Command: `python3 scripts/check_docs.py`. |
| REL-01 | R-01, R-15, R-16 | Full core tests and release build pass; packaged app signature verifies; LaunchServices keeps candidate alive for at least 5 seconds and it exits cleanly without an attributable crash. | **FAIL / BLOCKED**, core command exit 1, so release packaging and candidate launch were not run. Core run completed 268 tests in 26 suites with 7 issues. `RealTransportHangTests.testCoordinatorCompletesAfterPriv01ShapedHTTP11Response` had 4 issues: no delivery within two seconds of clean peer close, zero outcomes, empty assistant text instead of `PRIVACY_CANARY_ASSISTANT_003`, and the expected mock-shaped SSE completion did not occur. `AdversarialTransportSocketTests.testCoordinatorCompletesOnDoneBeforeKeepAliveClose` had 3 issues: no delivery before deadline, empty answer instead of `PONG`, and no completed outcome while the peer remained open. The HTTP/1.0-shaped response and closed-SSE comparison tests passed. `fastReplyRefreshesOnFirstIdleTick()` also passed in this same run; this does not make the full gate green. | Command: `sh scripts/test-core.sh`. Preserved failure: `docs/development/checks/20261110-184208-sh-b6b110ba.json` and `.log`. No release app or launch transcript produced. |
| REL-02 | R-15, R-16 | Candidate ZIP and package contents satisfy the approved allowlist, member/mode and metadata rules; both checksum records are recomputed from bytes and match. | **NOT RUN**, no candidate was staged because the required core regression gate failed. | Expected artifact path (not created): `release/0.1.0-dev.20261110/`. Packaging command `python3 scripts/package_release.py --version 0.1.0-dev.20261110` was not run. |
| REL-03 | R-01, R-15, R-16 | Fresh external-scratch extraction succeeds; extracted bundle signature verifies; candidate smoke/quit passes and tested OS/architecture are recorded. | **NOT RUN**, no candidate exists to extract or launch; core regression failure blocks staging. | No extraction, signature, or candidate launch artifacts produced. |

## Supporting observations

- Environment commands passed: `swift --version` (Apple Swift 6.4, target arm64-apple-macosx26.0), `python3 --version` (3.9.6), `sw_vers -productVersion` (26.7.1), `sw_vers -buildVersion` (25G241), `uname -sm` (Darwin arm64), and `git rev-parse HEAD` (revision above). Their check records are in `docs/development/checks/` with run IDs `20261110-184337-swift-f58496da`, `20261110-184338-python3-6d7b5e2d`, `20261110-184445-sw_vers-64727646`, `20261110-184445-sw_vers-2e450a53`, `20261110-184338-uname-3a57fc32`, and `20261110-184338-git-60233b4a`.
- `RELEASE_NOTES.md` remains headed `# ForgetfulChat 0.1.0-dev.20261108`; it was not changed because staging is prohibited until core regression and documentation gates are green. The 0.1.0-dev.20261110 candidate directory was absent when checked.
- No package checksums, signature results, external-scratch extraction, LaunchServices candidate smoke, exit/crash-state record, or release-build hash are claimed.

## Limitations and next action

The run isolates the observed failures to the two HTTP/1.1 transport/coordinator test cases; this report does not assert a root cause. Source files are outside this worker's write scope. The source owner should inspect those failing cases and the HTTP/1.1 completion path, repair within the source assignment, and rerun `sh scripts/test-core.sh`. Only after both core regression and `python3 scripts/check_docs.py` are green should the release notes be advanced, the normal-build package command run, and REL-02/REL-03 integrity and LaunchServices checks executed. Preserve these failure records and this report during that follow-up.