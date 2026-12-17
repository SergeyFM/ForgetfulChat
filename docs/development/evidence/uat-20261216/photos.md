# Sent photos and similarity scores · 2026-12-16

Local 0.2.9-uat.20261216.3, macOS 26.7.1 (25G241) arm64, Swift 6.4.
R-07/R-09/R-15. User asked for visible sent photos, filenames, resized
dimensions and reusable per-attempt similarity scores.

AttachmentProcessor captures original dimensions including orientation.
VisionBudget reads the first submission's actual image parts after context
fitting. TranscriptViews shows the sanitized RAM copy and filename with a
resize suffix only when dimensions changed. Explicit HTML export includes
the caption. ReferenceMatch accepts similarity_score and legacy score.
ChatsStore associates each score with a numbered candidate. RequestBuilder
includes a bounded history exchange for the latest scored batch, without
replaying the images. Scores are model estimates, not calibrated metrics.

## Checks

- Focused sh scripts/test-core.sh filter for transformsSupportedImagesAndReportsOutputMIME,
  fiftyTurnReferenceLoop and referenceFeedbackAndVisionBudget exited 0 (3/2).
  PNG and JPEG, original 2400x900, intake 2048x768, sent 768x288, both
  captions and escaped export passed. The scripted 50-turn run retained
  numeric scores, preserved an unchanged filename and supplied #5, #9, #45
  in descending order in the next request without base64.
- sh scripts/build.sh -c release and python3 scripts/package_release.py
  --version 0.2.9-uat.20261216.3 --skip-build exited 0. SHA-256
  a704890d11b52b0a6841c09963b1e7fd9c687f2a3985aacd8a9199f644646045.
  ZIP CRC, staged bytes, 13 extracted hashes and strict deep signatures of
  staged and extracted apps passed. Local ad-hoc Apple silicon UAT only.
- Fresh ditto extraction, LaunchServices fm.sergey.ForgetfulChat PID 95244,
  active console, Accessibility trusted, isolated HOME/CFFIXED_USER_HOME and
  synthetic config with ephemeral loopback chat mock. Temporary AppKit
  drag source and AX probe opened New Chat, dropped a synthetic picture.png,
  observed its chip, pressed Send, confirmed a JPEG data URL at the mock,
  verified the sent preview and exact caption picture.png (1200x800 -> 768x512),
  pressed the photo and observed the enlargement window. Normal exit.
  The drag used the drag pasteboard only. No general clipboard changes.
  Post-launch PID-only fs_usage filesys trace, 8 s, exit 0, 1505 rows and
  zero WrData matches. Only unchanged config in temporary home. Temporary
  extraction, fixture and home removed. No full privacy or platform claim.
- Two full wrapper runs, a focused audio suite and the isolated Voice Mode
  test exited 1 due to missing Swift Testing completion. The native driver
  independently recorded passed=true, one Stop and adjacent controls in
  order. Replaced the test-only NSApp.run/stop loop with bounded event
  dispatch. No assertion, production code or packaged binary changed.
  A separate live synthetic dog run passed, ranking #1 (86/100) ahead of
  #2 (84/100) and discussing tail details in both reviews.
- The event dispatch experiment also exited 1 without a complete result,
  so it was reverted. Original harness with fresh temporary home and
  separately --no-parallel also exited 1. No cause established. Of 549 listed
  tests, 548 have passing wrapper summaries across separate runs. First
  four suites 59, audio excluding the missing Voice Mode layout result
  19 (exit 0), remaining 68 suites 470 (exit 0) using --skip-build and
  per-suite filters with gallery tests isolated and FC_RUN_REFERENCE=1.
  No complete full-suite pass claimed. The missing result is outside the
  photo workflow. Follow up on AppKit test helper termination separately.
