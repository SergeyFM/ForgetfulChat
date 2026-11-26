# Accepted 0.2.4 release — 2026-11-26

The user tested and accepted `0.2.4-uat.20261125.1` and requested brief release
checks. Local 0.2.4 promotes that behavior. The unsigned app executable is
byte-identical to the accepted candidate after removing signatures in scratch
copies. The screenshot executable matches the final package. No app behavior changed.

## Actual checks

Host: macOS 26.7.1 (25G241), arm64, Swift 6.4; compatible MacOSX26.5 SDK selected
by the wrapper. Actual native driver confirmed console UID match, Accessibility
and keyboard event permissions; no microphone permission was requested.

- `sh scripts/build.sh -c release`: exit 0. Existing redundant-Void and toolchain
  linker search-path warnings remain.
- `sh scripts/test-core.sh --filter 'SettingsFollowupTests|FollowupControlsTests'`:
  exit 0, 12 tests/2 suites. No extensive rerun; accepted UAT has 498/73 evidence.
- `python3 scripts/package_release.py --version 0.2.4 --skip-build`: exit 0.
  Initial staging exposed stale generated quick-start prose. Preserve initial
  output in ignored build storage, correct prose and generate final package;
  app payload is unchanged.
- Fresh ditto extraction, strict/deep signature, both executable modes0755,
  CLI help, ZIP CRC and all12 payload hashes: pass.
- Native LaunchServices opens isolated exact bundle, sends one synthetic prompt
  to bounded loopback fixture, displays answer, opens Settings and TTS panes,
  captures three owned-window screenshots and quits normally. Launcher exit0;
  PID72018. No paid/live-provider call, microphone capture or clipboard mutation.
- Temporary home retained only its unchanged synthetic config; owned app,
  launcher, fixture server and temporary home cleaned. This directory check is
  scoped hygiene evidence, not a new process-attributed privacy trace.
- `python3 scripts/check_docs.py`: exit0,18 requirements/87 cases, diagrams,
  local links and legacy usage CSV/XLSX consistency. Working publication pattern
  audit exit0 after redaction; remaining review hits are fixtures/sanitizer code.

Cases: REL-01/02, host-specific REL-03, DOC-01/02/03/04.
Requirements: R-01, R-15, R-16, R-18. Definitions/statuses are not upgraded.

## Evidence and limits

[Package metadata](package.json), [native metadata](gui.json),
[publication audit](../../../release/PUBLICATION_AUDIT.md),
[Public usage summary](../../../../README.md#development-token-usage).

Final archive SHA-256: `bc7179dcbb832477bceb252d30d0f16be58b51394387fc44c3d023aeda57e71c`.
Ad-hoc signed and not notarized. Historical full privacy/UI/IME, physical
microphone, minimum macOS14, Intel and quarantine gates stay unclaimed.
No remote upload. Private original-history backup is outside the project.
Redacted paths use HOSTHOME and private addresses use a reserved documentation
address. Historical hashes identify original private evidence, not redacted bytes.
