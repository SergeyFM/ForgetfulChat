# Z-Image Turbo provider UAT — 2026-11-17

## Scope and outcome

Added the Z-Image Turbo image provider and made it the default for image
generation. This UAT used build `0.1.0-uat.20261117.5` on macOS 26.7.1
(25G241), arm64. The GUI run used a temporary app home; the app PID was not
retained in the evidence.

The provider profile is OpenAI-compatible at
`http://127.0.0.1:8420/v1`, model `z-image-turbo`, image size `512x512`, and
`steps=9`. No authentication is configured. A model-list request returned
HTTP 200 and included `z-image-turbo`. In the packaged app, the Settings page
showed this profile and selected it as the image default. The preview used
`/images/generations`, `n=1`, `response_format=b64_json`, size `512x512`, and
steps `9`. After explicit confirmation, **Generate Test Image** succeeded and
the app reported that it validated the returned image. The result was discarded
from memory; no image file was saved.

The active account's settings save was confirmed after leaving Settings and
reopening it. A filtered metadata check showed the Z-Image profile as default;
the settings file remained mode `0600`. Existing profiles, including a
pre-existing local Mock chat profile, were left unchanged. No permission prompt
or permission change was observed, and the check did not use the clipboard.
The QwenBuilder profile/skill and `builder_project` tool were not available in
this environment; the project scripts were used and no builder usage counters
were invented.

## Build, tests and package

The release build command `sh scripts/build.sh -c release` exited 0. The
archive was assembled with
`python3 scripts/package_release.py --version 0.1.0-uat.20261117.5 --skip-build`
(exit 0). The provider-focused run passed 72 tests in 13 suites; the isolated core run passed
405 tests in 55 suites; the separately run image-gallery suite passed 5 tests
in 1 suite. All three test commands exited 0 with final summaries. Transcripts
are in this directory. Tests are deterministic/local; only the explicit app
provider test contacted the configured image service.

The first isolated run before fixture updates failed with 21 test issues. The
stale tests assumed Stable Diffusion was still the default, expected SD seed
fields from new Z-Image requests, or counted only the earlier bundled image
profiles. The changes were limited to test fixtures and expectations: SD seed
tests now select SD explicitly, and default-selection tests assert Z-Image.
No additional application behavior was changed to make those tests pass.
An earlier default parallel runner invocation exited 0 without a final summary
(395 tests started/375 completed and 56 suites started/42 completed); it is not
counted as a pass. The complete serial-isolated runs above are the accepted
results.

The staged archive is
`release/0.1.0-uat.20261117.5/ForgetfulChat-0.1.0-uat.20261117.5-arm64.zip`.
Its SHA-256 is
`7b80d73048c7d0334aeb28e7ff7df9907643d4e9e9e49cd408e86e876c207757`.
ZIP CRC passed; all 10 payload-manifest rows matched; packaged and fresh-extract
code-signature checks passed. Archive verification is in
`archive-verification.txt`. The archive contains 18 allowlisted members and no
`.DS_Store`, config file, or VCS metadata.

## Findings and limits

- The build used the MacOSX 26.5 SDK fallback because the selected 27.0 SDK's
  SwiftUI macro plugin is absent from Command Line Tools. The build also logged
  missing Command Line Tools framework/library search paths and pre-existing
  trailing-closure warnings in `App.swift`; none prevented the successful
  release build.
- The staging directory has a `.DS_Store` alongside the ZIP. It is outside the
  archive. Distribute the ZIP rather than the whole staging directory, or remove
  that Finder metadata before sharing the directory.
- This is a signed UAT artifact, not a notarized public release. LaunchServices
  acceptance, quarantine/Open Anyway, the full privacy trace, macOS 14, Intel,
  and the full UI/IMG/SAVE acceptance matrix remain open. No OS permission
  changes were made during this run.
- A standalone Python decode diagnostic could not use Pillow because it is not
  installed in the environment. The packaged app's explicit image test did
  validate the returned image successfully.
