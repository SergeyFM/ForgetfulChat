# Candidate prompt visibility · 2026-12-16

Local 0.2.9-uat.20261216.4 on macOS 26.7.1 (25G241), arm64, Swift 6.4.
R-07/R-15. Each numbered candidate renders its immutable image request's
prompt as selectable plain text under the image. Explicit copy uses the
existing clipboard owner. Explicit HTML export includes the escaped prompt
and counts it in the export preflight. No new automatic persistence.

- sh scripts/build.sh -c release and python3 scripts/package_release.py
  --version 0.2.9-uat.20261216.4 --skip-build succeeded. ZIP SHA-256
  4c2a9112bb3207bdc129b859db6b5b4a26ca0763e12d441a1cc50f687204d54d.
  External checksum, CRC, staged bytes, 13 extracted hashes and both strict
  signatures passed. Local ad-hoc UAT only.
- Active console, Accessibility trusted, fresh LaunchServices instance of
  extracted fm.sergey.ForgetfulChat PID 1807. Temporary HOME/CFFIXED_USER_HOME
  and synthetic settings. AppKit drag source dropped picture.png, AX probe
  submitted “Recreate this image, 2 turns”. Loopback mocks verified both
  generation bodies. AX confirmed “Dog with a curly tail” and “Dog with a
  tightly curved tail”, the prompt copy control and final ranking. No general
  clipboard action. Normal exit, only unchanged config in temporary home.
  Post-launch PID-only fs_usage filesys trace 8 s, exit 0, 1541 rows, zero
  WrData matches. Scoped native evidence only.
- sh scripts/test-core.sh focused filters for ContextualImageBatchTests and
  ImageSeedUATTests passed 12 tests, ChatExportTests passed 3 (both exit 0).
  The scripted 50-turn check verified each original prompt, all 50 export
  labels and omission of the last unused suggestion. No full-suite rerun or
  resolution of the preceding Voice Mode test completion issue claimed.
