# Code cleanup and release validation — 2026-11-20

## Candidate and environment

- Current candidate: `0.1.0-uat.20261120.5`.
- Checked on macOS 26.7.1 (25G241), arm64, Apple Swift 6.4.
- SDK selection used MacOSX26.5 because the installed CLT lacks the SwiftUI
  macro plugin required by MacOSX27.0.
- Release executable SHA-256:
  `b292fe1b85ed35263d33c1f721ab41b2fbaabf18de4609012d03925f2cde14c3`.
- ZIP SHA-256:
  `c76e24407517c93dadce6f3e5003ca5093e7d3813bcf54d35c66d85db85553aa`.

## Cleanup and corrections

- Removed the obsolete `thoughtAutoCollapseDelaySeconds` declaration and its
  stale test. Thought visibility is controlled by explicit state and no longer
  uses a collapse timer; the decision-matrix test verifies that terminal turns
  do not auto-collapse or override a manual choice.
- Removed unused temporary-shell setup from two pure eligibility tests and
  rewrote two optional-map closures to remove Swift trailing-closure ambiguity
  warnings.
- Repaired the synthetic GUI fixture and accessibility driver to select the
  configured loopback provider, target the composer, and recognize current
  image-action/result accessibility roles.
- Fixed the privacy harness trace mode, tracer-state validation, pre-launch
  process capture and macOS `/private/var/folders` path normalization. A
  synthetic attachment was not submitted in the packaged privacy UI run, so the
  recorded PRIV-01 result remains partial.
- Removed a stale AppShell test that referenced the deleted thought-collapse
  timer. Replaced the synthetic gallery image's system color with an explicit
  calibrated RGB fixture.
- Fixed gallery display resolution to safely handle a missing active window or
  main screen instead of force-unwrapping AppKit's optional globals. The open
  gallery refresh regression test exposed the crash and now passes.
- Updated `scripts/test-core.sh` to require Swift Testing's final pass summary
  and exact discovered test counts. Its default run isolates suites, and runs
  each AppKit gallery test in its own helper because the aggregate helper ended
  during gallery tests before reporting completion.

## Validation

| Check | Result | Evidence |
|---|---|---|
| Core tests | Exit 0. All 440 discovered tests passed in 65 isolated runs: 59 suite runs plus six separate gallery tests. Every run's reported count matched discovery. | `core-tests-final.log` |
| Aggregate runner diagnostic | The prior unfiltered Swift Testing helper exited without its final summary. The wrapper correctly returned exit 1; it is retained as a diagnostic and is not counted as a pass. | `core-tests-aggregate-host-exit.log`, `.exit` |
| Release build | `sh scripts/build.sh -c release` exit 0. Swift source warnings are resolved; the active CLT linker still reports two absent auxiliary search paths. | `release-build-final.log`, `.exit` |
| Package build | `python3 scripts/package_release.py --version 0.1.0-uat.20261120.5` exit 0. | `package-final.log`, `.exit` |
| Archive and bundle | ZIP CRC, literal allowlist, all ten payload hashes, sidecar checksums, original and fresh-extract ad-hoc signatures passed. Bundle ID and build label match; minimum OS is 14.0 and architecture is arm64. | `package-validation.json` |
| Fresh-extract launch | LaunchServices opened the extracted candidate as PID 76311, kept it alive for five seconds, and terminated it normally. The synthetic home remained empty and was removed. | `package-validation.json` |
| Earlier synthetic GUI smoke | On candidate .20.4, one loopback chat, image-generation request and image download passed in a temporary home; clipboard stayed unchanged. This was not rerun on .20.5 because the only product change is the tested gallery display fallback. | `../gui-smoke/20261120-120941-473561/evidence.json` |
| Packaged privacy UI smoke | Candidate .20.4 completed the documented synthetic flow and pre-launch filesystem trace. Attachment submission and tagged-thought display were not verified; this remains partial PRIV-01/R-12 evidence. | `../privacy/20261120-132638-priv01/` |
| Packaged privacy UI follow-up | Candidate .20.5 completed the harness on the exact bundle: two synthetic chats, image generation, normal quit and empty reopen. Attachment submission and tagged-thought display remain unverified, so this is partial PRIV-01/R-12 evidence. | `../privacy/20261120-143833-priv01/` |
| Signing identities | The only valid identity is the self-signed `SecretChat Development` certificate; no Developer ID Application identity is available. | `signing-identities-final.log`, `.exit` |
| Docs and whitespace | The documentation checker and `git diff --check` both exit 0 after the privacy-evidence update. | `docs-check-privacy-followup.log`, `docs-check-privacy-followup.exit`, `diff-check-privacy-followup.log`, `diff-check-privacy-followup.exit` |

Archive: `release/0.1.0-uat.20261120.5/ForgetfulChat-0.1.0-uat.20261120.5-arm64.zip`.

## Release readiness

This is an ad-hoc-signed UAT candidate, not a normal public release. It is not
notarized. The available self-signed development identity cannot sign for
Developer ID distribution or support notarization. Full actual-app privacy,
remaining UI/IME cases, macOS 14 runtime, Intel, and the quarantined-download
first-launch flow remain open. Do not describe or publish this package as a
final distribution until the signing and acceptance gates are completed.

The earlier packaged GUI smoke remains tied to .20.4. Candidate .20.5 now also
has a partial packaged privacy run; its successful harness result does not close
PRIV-01 because attachment submission and tagged-thought display were not
verified. Full UI/IME, privacy, minimum-OS, Intel, quarantine and trusted
distribution acceptance remain open.
