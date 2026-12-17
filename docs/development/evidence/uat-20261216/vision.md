# Vision-guided recreation · 0.2.9-uat.20261216.2 · 2026-12-16

macOS 26.7.1 (25G241) arm64, Swift 6.4. User correction supersedes the
first candidate's RGB heuristic and special button. R-07/R-09 use ordinary
Send. The active chat provider must support two images. Direct English
requests use local intent recognition. An unclear recreation question can
be answered in chat with a count. A configured batch limit below the request
blocks generation. The app supplies the original, feature instructions,
current candidate, current and best prompts to the vision model. The model
judges each candidate on the same requested scale. The app ranks scores,
retaining the earlier attempt on ties. The result is a model judgment.

## Verification

- Initial focused run exited 1. Swift Regex rejected the count pattern's
  lookbehind. Switched to NSRegularExpression and checked both exact examples.
  FC_RUN_REFERENCE=1 sh scripts/test-core.sh --filter ContextualImageBatchTests
  then passed 9 tests (exit 0). Scripted 50-turn run used 51 vision and
  50 generation admissions, checked feature emphasis, prompt replacement,
  image counts and the #5, #9, #45 ranking. Clarification made no request
  until answered. Checked 40 turns, invalid reply repair, Stop and stale
  completion. Live synthetic blue square with Qwen4 Splash and Z-Image Turbo
  produced 85/100 twice and ranked #1 before #2.
- sh scripts/build.sh -c release and python3 scripts/package_release.py
  --version 0.2.9-uat.20261216.2 --skip-build exited 0. R-15 archive SHA-256
  a66e5b11c25c9fc99551b642582ce87d0e590663984bef399bdcbbe6499dd869.
  External checksum, CRC, staged bytes, 13 extracted hashes and both strict
  signatures passed. Local ad-hoc candidate only.
- Fresh ditto extraction, LaunchServices, fm.sergey.ForgetfulChat PID 91749,
  active console with Accessibility trusted. Temporary HOME/CFFIXED_USER_HOME,
  synthetic two-model fixture. New Chat, picker 403×20 pt, gear, sheet,
  Done, star, Cancel, normal exit. Post-launch PID-only fs_usage filesys
  trace 8 s, exit 0, 1361 rows, zero WrData matches. Only the unchanged
  synthetic config remained. No clipboard action. No broad privacy claim.
  Recreation tests use the application core, not a GUI drag-and-drop run.
- Final live test used a Z-Image Turbo synthetic dog reference, cleared the
  chat, then submitted the photo and “Recreate this image, 2 turns. Pay
  special attention to the tail.” Qwen4-35B-A3B-OUnc-oQ6e-splash described
  a tightly curled cream tail, criticized the first as oversized and fan-like,
  scored 74 and 76, and reported #2 then #1. Both critiques identified remaining
  differences. The source prompt requested Shiba Inu while the judge described
  an Akita. No claim of breed accuracy, human preference or 50 live generations.
  No reference or generated files were saved.
- FC_RUN_REFERENCE=1 sh scripts/test-core.sh exited 0, 549 tests in 78 isolated runs.
