# Silver eraser app icon — 2026-11-14

User selected concept 7 and requested a transparent PNG in img, app integration,
and a README image. The built-in image_gen tool removed the background;
the edit prompt is preserved in img/icon-prompt.txt.

Assets: img/ForgetfulChat.png (1254 × 1254, RGBA) and
img/ForgetfulChat.icns. Native sips/iconutil produce all standard and Retina
representations. The packager regenerates the ICNS, embeds it under bundle
Resources, sets CFBundleIconFile and requires the resource during validation.
README displays the source PNG at 192 px. No session/privacy behavior changed.

Checked build: 0.1.0-uat.20261114.2, macOS 26.7.1 (25G241), arm64.
Previous UAT artifacts were preserved. New app and ZIP are under
release/0.1.0-uat.20261114.2/.

Actual checks:

- `sh scripts/build.sh -c release`: exit 0; build.log.
- `sh scripts/test-core.sh`: exit 0, 285 tests / 30 suites; tests.log.
- `sh scripts/build-icon.sh`: exit 0 outside the restricted sandbox.
- `python3 scripts/package_release.py --version 0.1.0-uat.20261114.2 --skip-build`:
  exit 0; package.log.
- PNG decoded alpha range 0–255 and all four corners transparent; bundle plist,
  all ICNS representations, source/bundle/ZIP equality, ZIP CRC, original and
  fresh-extract strict signatures: exit 0; asset-validation.log.
- `python3 scripts/check_docs.py`: exit 0; 18 requirements, 78 acceptance cases,
  diagram, link and usage consistency checks passed.

Initial build and icon conversion failed under the restricted sandbox; reruns
outside it succeeded. A validation probe initially expected modern `icp4/icp5`
tags; iconutil emitted valid `ic04/ic05` entries. Corrected representation checks
passed. This was a probe assumption, not an asset defect.

This verifies the icon and packaging component of R-15, not full release
acceptance. GUI launch, minimum-OS/Intel and quarantine acceptance were not rerun.
Hermes builder ledger tools were unavailable; its audit was not edited.
