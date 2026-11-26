# Chat interface focus and status follow-up — 2026-11-20

## Environment and build

- Source release build: `sh scripts/build.sh -c release`, exit 0.
- Tested executable SHA-256: `3bb6474bfa886a5796758b1e999bb874271252ec3564c17c8d94047ae42cc367`.
- macOS 26.7.1 (25G241), arm64; SDK selected by `scripts/select_sdk.py`: macOS 26.5.
- Active console account matched `/dev/console`. GUI input preflight: PASS.
- Temporary app bundle: `com.sergeyfm.ForgetfulChat.UIProbe`, PID 48433, ad-hoc signed.
  It contained the tested release executable and ran with `CFFIXED_USER_HOME` set
  to a temporary directory. Its settings contained the synthetic GUI mock only.
- A loopback-only mock server recorded one `POST /v1/chat/completions` with status
  200 and one completed synthetic stream. No real provider or image request ran.

## GUI observations

- On first launch, the focused accessibility element was the window; the sidebar
  New Chat button had no blue focus box. The button remained visible and usable.
- A pointer drag moved the composer divider from 110 to 120 points. The separator
  stayed neutral grey, and the save completed without an error. Cursor handling
  uses `NSCursor.resizeUpDown` on hover; the CUA screenshot cursor overlay does
  not expose the underlying macOS cursor glyph for independent visual confirmation.
- The synthetic slow response reached Completed. Hovering `avg ≈ 18.7 tok/s`
  displayed: “Average estimated output tokens per second for this response.”
- No clipboard action or real user settings change occurred. The isolated app,
  mock server and temporary home were removed after the check.

## Automated checks

- `sh scripts/test-core.sh --filter ComposerLayoutSettingsTests`: exit 0, 6 tests / 1 suite.
- `sh scripts/test-core.sh --filter StatusAndSessionSettingsTests`: exit 0, 7 tests / 1 suite.
- `sh scripts/test-core.sh`: exit 0 but no final run summary was emitted; it is
  not counted as a full-suite pass.
- `python3 scripts/check_docs.py`: exit 0; 18 requirements and documentation
  consistency passed after the interface and release documentation updates.
- `python3 scripts/package_release.py --version 0.1.0-uat.20261120.3`: exit 0.
  The archive is `release/0.1.0-uat.20261120.3/ForgetfulChat-0.1.0-uat.20261120.3-arm64.zip`
  with SHA-256 `64de2dd3f7a211719f4727b31c2f448aeb55fb359adbe3af83ebee578b953a67`.
  ZIP CRC, 10 payload hashes, original bundle signature and fresh-extract
  signature passed. The fresh bundle ID is `fm.sergey.ForgetfulChat` and its
  build label is `0.1.0-uat.20261120.3`.

This is scoped UI evidence for UI-01 and UI-08, not full UI, privacy, minimum-OS,
Intel, quarantine or notarization acceptance.
