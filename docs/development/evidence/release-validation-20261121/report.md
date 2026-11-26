# Release validation — 2026-11-21

## Earlier UAT candidate .21.2 and host

- Candidate: `0.1.0-uat.20261121.2`, packaged from the current source tree for
  arm64 on macOS 26.7.1 (25G241), Apple Swift 6.4.
- Bundle ID: `fm.sergey.ForgetfulChat`; minimum OS metadata: macOS 14.0.
- App executable SHA-256:
  `93d98fa6cd2350037ba2416bdd7d05ba82be188a7d9efb05af5356678f9e3d77`.
- ZIP SHA-256:
  `f3ce6a44fd5fe8fb4b8969959e8b5ad184ccd32e288ce873de9bfd94e8c2082f`.
- Signature: ad-hoc, no Team ID. No Developer ID Application identity or
  notarization is available.

## Checks

| Check | Actual result | Artifact |
|---|---|---|
| Core suite | `sh scripts/test-core.sh` exit 0; all 440 discovered tests passed in 65 isolated runs. Request-builder/action tests include Provider default and explicit output-dimension overrides. | `core-tests-summary.log` |
| Release build | `sh scripts/build.sh -c release` exit 0. Toolchain selected MacOSX26.5 SDK because the installed CLT lacks the MacOSX27.0 SwiftUI macro plugin. Linker printed two missing auxiliary-search-path warnings. | `release-build.log` |
| Package and archive | `python3 scripts/package_release.py --version 0.1.0-uat.20261121.2 --skip-build` exit 0. The packager verified the ad-hoc signature and release allowlist; ZIP has 18 members, CRC pass and sidecar SHA-256. | `package.log`, `release/0.1.0-uat.20261121.2/VALIDATION.md`, `SHA256SUMS`, ZIP sidecar |
| Fresh extract | macOS `ditto -x -k` preserved executable mode 0755. The fresh signature verified; LaunchServices opened the exact extracted path as PID 99599, the process remained alive for five seconds, then exited after SIGTERM. The temporary home contained zero files. | `fresh-extract-launch.log` |
| Documentation | `python3 scripts/check_docs.py` and `git diff --check` exit 0. The requirement count, weight, cases, diagrams, links and measured usage views remain consistent. | `docs-check.log`, `diff-check.log` |
| Privacy harness syntax | Shell syntax check and Python mock-fixture compile both exit 0. | `harness-check.log` |
| Signing | `security find-identity -v -p codesigning` exit 0: one identity, the self-signed development certificate; no Developer ID Application identity. | `signing-identities.log` |
| Privacy UI | Partial app-driven PRIV-01..06 evidence is recorded against UAT .20.5; the full matrix remains open. The .21.2 package has a newly built executable hash and did not receive an exact-binary privacy rerun. | [Privacy evidence](../privacy/); [R-12 register](../../../requirements-and-tests.md) |

The initial fresh-extract attempts used a Python ZIP extraction path that did
not preserve executable permissions; one LaunchServices helper also returned
a generic failure. The corrected check used macOS `ditto` and passed. A task-
created .21.1 draft package was removed before delivery because it carried the
previous release-notes heading; .21.2 contains the corrected UAT note.

## Readiness

This is a staged ad-hoc-signed UAT package, not a normal public release. Its
source was previously UI-tested against .20.5, but full current-binary privacy
acceptance, remaining UI/IME cases, macOS 14 runtime, Intel, quarantine first
launch, Developer ID signing and notarization remain open. Do not distribute it
as a final public build.

## Version 0.1.0 package

At the author's request, the app was repackaged as `0.1.0` without a UAT suffix.
The package changes version metadata, release notes and its generated README
heading (“Quick start”); product source is unchanged. It remains an ad-hoc-signed
development snapshot, not a signed/notarized public distribution, and was not
published.

- Package command: `python3 scripts/package_release.py --version 0.1.0`, exit 0
  (includes a release rebuild).
- Bundle metadata: `fm.sergey.ForgetfulChat`, version/build `0.1.0`, arm64,
  minimum macOS 14.0; app executable SHA-256
  `12adf6d4fb25f882b26415e3f4e9a3605dbc00017b219491e6bb43efdecb7228`.
- Archive: `release/0.1.0/ForgetfulChat-0.1.0-arm64.zip`; SHA-256
  `28a97c004cb685ae56bdd7795f166f0efa0fe0837bd4e8db791a30cb3e24e147`.
- ZIP CRC and 18-member allowlist pass; `ditto` extraction retained mode 0755;
  strict signature verification passed. LaunchServices opened the exact extracted
  bundle as PID 557, alive at five seconds, then it exited after SIGTERM. The
  isolated temporary home contained zero files.

Evidence: `package-0.1.0.log` and `version-0.1.0-smoke.log`. Full privacy
acceptance still applies only partially to the prior .20.5 executable; the
0.1.0 executable did not receive an exact-binary PRIV-01..06 run. Public signing,
notarization, quarantine, minimum-OS, Intel and full UI/privacy acceptance are
still release blockers.
