# UAT validation — 2026-11-14

Build: **0.1.0-uat.20261114.1**, bundle `fm.sergey.ForgetfulChat`.
Checked on macOS 26.7.1 (25G241), arm64, Apple Swift 6.4 with the wrapper-selected
MacOSX26.5 SDK. The packaged executable and archive hashes are in validation.json.

- Full regression: 285 tests / 30 suites, exit 0. New focused checks: 16 / 4, exit 0.
- Release build, ad-hoc signature, strict signature verification, ZIP CRC and clean
  allowlist inspection passed. Fresh extraction was signature-verified and launched
  through LaunchServices using a temporary app home; no credentials bundled.
- Native GUI: Add Provider menu, chat addition with selected editor, shared image
  details, image addition and Cancel passed. Fresh launch displays both local presets.
- Live requested use case passed on the exact packaged executable: Local Qwen
  generated a butterfly description; “now generate a picture from this description”
  called the native local image service; a butterfly image and Save Image control
  appeared in the same chat. Screenshot visually checked in the chat's CUA output.
- Explicit settings Save produced only config.json in the synthetic home, mode 0600,
  with no butterfly prompt. Personal settings hash unchanged. Native Quit confirmed;
  original app PID 48917 no longer existed (numeric exit status was not captured).

These results establish the named UAT changes, not full production acceptance.
No continuous filesystem trace, minimum macOS 14/Intel host or actual quarantined
external download was checked. Earlier case-matrix and SAVE partials are preserved.
The old inventory describes the old candidate and is not promoted to current-build
full acceptance. All operator prerequisites remain documented in the historical resume.

The first Save attempt lacked the standard Application Support parent in the fresh
synthetic home and wrote nothing; creating that fixture parent and repeating explicit
Save passed. Earlier sandbox/compile failures and their corrections are retained in
validation.json. Existing user settings and protected older receipts were not changed.

Usage CSV/XLSX exports contain historical measured values. Current Codex session
usage is unavailable; no estimates were fabricated. The UAT ZIP is local, ad-hoc
signed and unnotarized; no upload or public release was performed.
