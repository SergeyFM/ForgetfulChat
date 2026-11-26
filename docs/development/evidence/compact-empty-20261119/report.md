# Compact empty chat and sidebar recovery — 2026-11-19

Candidate **0.1.0-uat.20261119.2** was built and staged for UAT on macOS 26.7.1 (25G241), arm64. It is ad-hoc signed and not notarized.

## Changes

- Empty chats display an 88-point “Send a message to start” prompt instead of expanding an empty transcript across the detail pane. Once a message exists, the normal scrollable transcript fills the available area.
- Submitting a blank chat name leaves the stored title unchanged and ends edit mode. Open, Rename and Delete actions return immediately; selecting the title opens the chat.
- The sidebar New Chat row is indented to align its plus icon with chat-row icons.

## Verification

- `sh scripts/test-core.sh`: exit 0; 415 passing test records across 56 passing suites; no failure records.
- `sh scripts/build.sh -c release`: exit 0.
- Packaged native GUI check: the actual bundle launched through LaunchServices from a fresh temporary home, PID 28186, bundle `fm.sergey.ForgetfulChat`, release label `0.1.0-uat.20261119.2`. Accessibility and keyboard-posting preflight passed; invoking user matched the active console account.
- The screenshot shows the compact empty prompt and sidebar alignment. Accessibility checks verified blank rename restores all three row actions, removes the rename field, and title click opens the chat. Cmd+Q exited the app.
- No message was sent; no clipboard operation occurred; no Settings were opened or saved. The temporary home contained no files.

Detailed operator actions and observed results: [gui-actions.log](gui-actions.log) and [gui-observations.json](gui-observations.json). Screenshot: [gui-empty-chat.png](gui-empty-chat.png).

## Tooling note

The native QwenBuilder ledger/spec submission tool was not exposed in this session. The dated spec amendment, canonical requirement evidence and this evidence packet are preserved locally; no external ledger database was modified.

## Remaining acceptance

The complete UI/privacy matrix, active-stream Stop, long-status overflow, IME, macOS 14, Intel, quarantine/first-launch, and notarization/public-release checks remain open. No production privacy claim is made from this focused GUI check.
