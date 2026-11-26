# Final pre-operator-session regression report — 2026-11-08

**Assignment:** `final-regression-20261108`\
**Purpose:** Confirm the full core test suite and release build on the current source tree before the consolidated operator session. This is regression evidence only; it does not establish GUI, privacy-protocol, or release acceptance.

## Source and host

- Git revision: `b3026b809fcacf5af441bae997b1977b452f9809` (`b3026b8`), branch `main`.
- The worktree was already dirty at preflight, as expected. It was not cleaned. Existing modifications were retained; this worker made no code changes.
- Host: macOS 26.7.1 (build `25G241`), `arm64`.
- Report prepared: 2026-11-08 16:56+03:00.

## Regression commands

| Command | Result | Duration | Check ID | Timestamp | Evidence |
| --- | --- | ---: | --- | --- | --- |
| `sh scripts/test-core.sh` | Exit 0; **267 tests in 26 suites passed**. This matches the expectation of 267 tests in 26 suites from `20261108-report.md`; no discrepancy. | 33.893 s | `20261108-165339-sh-f3495956` | Check ID timestamp 2026-11-08 16:53:39+03:00; recorded 16:54:13+03:00 | `docs/development/checks/20261108-165339-sh-f3495956.json` and `.log` |
| `sh scripts/build.sh -c release` | Exit 0; production build completed. The build selected `MacOSX26.5.sdk` because the `MacOSX27.0.sdk` SwiftUI macro plugin was unavailable in the installed CLT. | 11.505 s | `20261108-165419-sh-23043576` | Check ID timestamp 2026-11-08 16:54:19+03:00; recorded 16:54:30+03:00 | `docs/development/checks/20261108-165419-sh-23043576.json` and `.log` |

## Scope boundary

- No candidate regeneration.
- No app launch or GUI use.
- No release-artifact changes.
- No code changes.
- The existing dirty worktree and release candidate were left in place; no cleanup or packaging action was performed.

## Documentation consistency check

| Command | Result | Duration | Check ID | Timestamp | Evidence |
| --- | --- | ---: | --- | --- | --- |
| `python3 scripts/check_docs.py` on the report draft | Exit 0; 18 requirements, weight 69, 78 acceptance cases, four full-label diagram pairs, local documentation links and measured usage views passed. | 0.395 s | `20261108-165544-python3-324247d5` | Check ID timestamp 2026-11-08 16:55:44+03:00; recorded 16:55:44+03:00 | `docs/development/checks/20261108-165544-python3-324247d5.json` and `.log` |

After recording this draft check, the report was updated. A final `python3 scripts/check_docs.py` check is run against the updated report; its exact check ID and exit are recorded in the assignment handoff and the standard check record under `docs/development/checks/`.