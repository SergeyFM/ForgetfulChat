# Local UAT 0.2.9-uat.20261216.1 · 2026-12-16

macOS 26.7.1 (25G241), arm64, Swift 6.4. User requested model selection,
Clear Chat retention, image compaction, limit checks, reference search and
local packaging. The app uses the existing provider/model settings pair for
the star. Existing valid choices still carry into New Chat. See SPEC amendment.

## Package and native checks (R-03, R-10, R-15)

- Both baseline and updated sh scripts/build.sh -c release exited 0 with
  the wrapper SDK. Existing linker search path warnings remain.
- python3 scripts/package_release.py --version 0.2.9-uat.20261216.1 --skip-build
  succeeded. ZIP SHA-256
  57e5e2b5833bc3c245a89633c28e906f191dc413384984c629ce480c7feae8f7.
  A supplemental verifier initially looked for the archive-only content
  manifest in staging. Corrected verification passed external checksum,
  CRC, staged bytes, 13 extracted content hashes and strict deep signatures
  of both staged and ditto-extracted bundles. Ad-hoc local build only.
- Active console, Accessibility trusted, separate LaunchServices instances of
  extracted fm.sergey.ForgetfulChat with temporary HOME/CFFIXED_USER_HOME.
  Extended the smoke-bundle and privacy-driver probes locally. Synthetic GUI
  fixture with second model, no clipboard actions or permission changes.
  New Chat → picker (403×20 pt) → Selected model settings → Model Settings
  → Done → Make default model. PID 87925 Cancel kept config byte-identical.
  PID 88152 Save then Cancel persisted the second ID on the default provider.
  Each home held only config.json. Both instances terminated normally.
  Post-launch sudo -n fs_usage -t 8 -w -f filesys limited to the respective PID
  exited 0, 1214/1268 rows, 0/1 WrData matches. Counts only, no raw paths
  retained. Scoped observations do not establish full privacy acceptance.

## Regression scope (R-03, R-04, R-07, R-09, R-16)

The eight TokenBudgetControlsTests passed (exit 0). Initial combined focused
runs exited 1 despite individual live passes. AppKit's named blue fixture
encoded as transparent on this host. Explicit device RGB produced [0,0,255]
in the comparison grid. The wire assertion now inspects the actual JSON
value instead of matching escaped JSON text. A diagnostic rerun before the
color correction also exited 1. Clear and vision/loop execution use core
or app-shell tests. The packaged GUI check covers the model controls only.
Provider token counts and visual similarity remain estimates. No claim of
semantic matching, full privacy, minimum OS, Intel or notarization acceptance.

Final synthetic checks used FC_RUN_REFERENCE=1 and FC_RUN_SPLASH=1.
The local Qwen4-35B-A3B-OUnc-oQ6e-splash model reported a 262144 window
and answered 13 × 17 with 221 through the app core. A separate direct
loopback request to count to 100 with max_tokens 8 returned finish_reason
length and usage.completion_tokens 8. The 1024-square fixture passed a
1024-token context with 256 reserved, including a JPEG data URL. White
after blue stopped the scripted search on attempt two of three. Local
Z-Image Turbo returned two real generations at the configured two-image
cap. RGB similarity was 86.8% then 85.4%, with attempt one retained as
closest. This checks ranking even when the correction fails to improve
the result. No generated output was saved.

FC_RUN_REFERENCE=1 FC_RUN_SPLASH=1 sh scripts/test-core.sh exited 0 with
547 tests across 78 isolated runs. The local package is under
release/0.2.9-uat.20261216.1/. No external publication.
