# Sidebar, status row and concise names — 2026-11-19

Candidate **0.1.0-uat.20261119.1** was built and staged for UAT on macOS 26.7.1
(25G241), arm64. It is ad-hoc signed and not notarized. This is a scoped
candidate record, not completion of full release acceptance.

## Changes

- The ForgetfulChat identity is in a sidebar header above Chats. The upper-right
  New Chat toolbar action is removed; the sidebar New Chat button and Cmd+N
  command remain.
- Chat rows use independent scrollable buttons for open, rename and delete. Both
  a same-name commit and a changed-name commit restore all row controls. Selecting
  a chat title opens it without entering edit mode. Same-name commits still set
  the manual-title flag without refreshing the shell.
- Generated names retain up to five whole words within 36 characters, with an
  ellipsis for omitted text. Long unbroken words are clipped on a Unicode
  character boundary. Attachment-only turns retain “Attachments”.
- Status shares the composer action row with Send and Stop. Its horizontal
  viewport yields width to the action buttons and scrolls status indicators.

## Verification

- `git diff --check`: exit 0.
- `python3 scripts/check_docs.py`: exit 0; 18 requirements, total weight 69,
  78 acceptance cases and four full-label diagram pairs.
- `sh scripts/test-core.sh`: final full run exit 0; 414 tests / 56 suites passed,
  with no failed test records. The initial run exposed the old 48-character title
  assertion and a concurrent socket timing failure. The title assertion was
  updated to the authorized 36-character behavior; the final full run passed.
  A separate `--no-parallel` attempt emitted only 181 tests / 21 suites and is
  not counted as full-suite evidence.
- `sh scripts/build.sh -c release`: exit 0. Existing linker path and unrelated
  App.swift trailing-closure warnings remain; changed UI/title code compiled.
- `python3 scripts/package_release.py --version 0.1.0-uat.20261119.1 --skip-build`:
  exit 0. ZIP CRC and all 10 payload hashes pass. The packaged and freshly
  extracted app both pass `codesign --verify --deep --strict`. The external ZIP
  checksum matches `SHA256SUMS`.
- Native packaged GUI: bundle `fm.sergey.ForgetfulChat`, PID 26555, build
  `0.1.0-uat.20261119.1`; invoking account matched the active console account.
  `AXIsProcessTrusted` and `CGPreflightPostEventAccess` both returned true.
  With a fresh temporary app home, the operator created Chat 1 and Chat 2,
  committed Chat 1 unchanged, selected it from Chat 2, renamed it to “Release
  plan”, and resized the window to its 760-point minimum width. Accessibility
  state showed Open/Rename/Delete after both commits and showed Chat 1 selected
  with no rename field. The inspected screenshot showed ForgetfulChat above the
  chat list, no upper-right New Chat control, and Ready/App RAM on the same line
  as Send at minimum width. No request was sent, clipboard content was untouched,
  and the temporary home had no saved config.

The AX screenshot was inspected inline through CUA; the stable test observations
are recorded in [gui-observations.json](gui-observations.json). After Quit, a
subsequent AX refresh reopened the app once as PID 26603; it was immediately
terminated through the app's SIGTERM cleanup handler. No Settings were opened or
saved, and no permissions were changed.

## Remaining acceptance

The full UI/privacy matrix, active-stream Stop and long-status overflow behavior,
IME behavior, macOS 14, Intel (if claimed), quarantine/first-launch, and
notarization/public-release checks remain open. No production privacy claim is
made from these focused tests.

Artifacts: `release/0.1.0-uat.20261119.1/ForgetfulChat.app`,
`release/0.1.0-uat.20261119.1/ForgetfulChat-0.1.0-uat.20261119.1-arm64.zip`.
