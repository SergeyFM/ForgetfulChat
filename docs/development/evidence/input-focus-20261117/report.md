# New-chat focus and optional prompt history — 2026-11-17

Build 0.1.0-uat.20261117.8, macOS 26.7.1 (25G241), arm64.
Existing cases UI-08/CFG-01/CFG-02, requirements R-13/R-10.

New empty chats request composer focus once the native text view attaches to
the active window. Existing nonempty chat views do not request focus on attachment.
Appearance & Behavior offers Use Up/Down arrows for prompt history. It defaults
to true for older settings; false restores native cursor navigation. The toggle
edits the draft and applies to the composer only after Save. Cancel discards it.
Home/End are independent of the toggle.

Release build exit 0. Serial core411 tests/56 suites exit0. New native regression
covers disabled recall without changing input, false preference round-trip,
legacy true default and Cancel without committed changes. Prior gallery6/1
checks from .7 were not repeated because gallery code was unchanged. Manual
new-chat focus/Settings GUI checks were not performed; native tests are scoped
regression evidence and do not close full UI/privacy/platform acceptance.

Packager exit0; ZIP CRC, 10 payload hashes and fresh-extract strict
signature pass. ZIP SHA-256 `dea5a5defe2d814f81badfde4aa357dce15c07b6001c982987ce98f961dca455`. Ad-hoc signed UAT distribution; previous
macOS14/Intel, quarantine and notarization gates remain open. No real provider
requests, host settings writes or clipboard changes were needed by these tests.
