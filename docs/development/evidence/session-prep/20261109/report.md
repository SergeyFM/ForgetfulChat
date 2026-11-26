# Operator session preparation — 2026-11-09

**Assignment:** `operator-session-prep2-20261109` (previous `operator-session-prep-20261109`)\
**Outcome:** Preparation evidence recorded; isolated-account actions and all acceptance cases remain open. Release readiness remains open.

## Candidate, staging and REL-04

- Candidate `0.1.0-dev.20261108` is unchanged. Its SHA-256 `46442f53e393ccb2ddd408adaa83b39744a16087dccade1f04e52dceed1fac3f` was independently verified twice (checks `20261109-094247-shasum-acd57386` and `20261109-094620-shasum-9be9960c`); the fresh extract `$FORGETFULCHAT_OPERATOR_STAGE/ForgetfulChat.app` passed `codesign --verify --deep --strict` (check `20261109-102106-codesign-3d04951a`). Prior staging reports the shared location as test-account reachable. Do not modify or repackage the ZIP.
- A separate REL-04 copy exists at `$FORGETFULCHAT_OPERATOR_STAGE/ForgetfulChat-REL04.app`: `ditto` exit 0 (`20261109-112421-ditto-06907282`), quarantine write exit 0 (`20261109-112452-xattr-664a345a`), readback exit 0 with exact value `0081;6af18335;ForgetfulChat-REL04-20261109;` (`20261109-112502-xattr-fc421683`), and `codesign --verify --deep --strict` exit 0 (`20261109-112503-codesign-bcdb65f5`). A later existence check confirmed the bundle directory at the shared path (exit 0, `20261109-114406-python3-9f537618`). This is preparation evidence only; Finder first-launch/confirmation remains open.

## Account and authorization

- Exactly one sudo authentication attempt was made through the recorded transient wrapper; the secret was supplied only on stdin and is omitted from project evidence. Redacted invocation shape: `printf '%s\n' '[REDACTED]' | sudo -S -p '' true`. Check `20261109-112236-python3-fc533e7b` exited 0; its captured log was empty (no stderr/output). No retry was made.
- `secretqa` was inspected and designated as the existing standard, non-admin local test account: `RecordType=dsRecTypeStandard:Users`, `UniqueID=502`, `PrimaryGroupID=20`, `UserShell=/bin/zsh`; `dsmemberutil` reported “user is not a member of the group” for `admin` (`20261109-112351-dscl-34cbce0c`, `20261109-112351-dsmemberutil-b1d3dc8b`). The home attribute was redacted by the check recorder and is not reproduced. No account was created and no credential is recorded.
- The account is designated but has not been logged into its own console desktop; account-specific GUI permissions and test-account launch checks remain operator work.

## Runner and privacy harness

Inspected the project runner and inputs:

- `scripts/gui-smoke.py`
- `scripts/privacy-driver.swift`
- `scripts/privacy-mock-server.py`
- `scripts/privacy-check.sh`
- `scripts/fixtures/gui-smoke-settings.json`

The GUI smoke runner requires the release build (`sh scripts/build.sh -c release`), Python 3, Swift compiler/SDK, a logged-in isolated account that owns the console session, and empty `~/Library/Application Support/ForgetfulChat`. Its invocation is `python3 scripts/gui-smoke.py --isolated-account <account-name>`; it writes generated evidence under `docs/development/evidence/gui-smoke/`. This is a mock GUI smoke check, not the UI acceptance suite. The inspected implementation builds its temporary app bundle from `.build/release/ForgetfulChatApp`; it does **not** consume the candidate ZIP, so it cannot be represented as exercising the archived candidate.

The privacy harness advertises `sh scripts/privacy-check.sh --scenario priv01..priv06`; it needs macOS, the mock server, canary fixture, and (for normal runs) a successful release build and executable. It is designed to create per-run evidence under `docs/development/evidence/privacy/`. The six scenario commands and actual app launch/trace requirements are listed in `docs/testing/privacy.md`. No harness scenario was run and no candidate build identity was established for one.

## Clipboard and GUI driver preflight

- Same-account context was recorded: `whoami=sergey`, `console_user=sergey`, driver `scripts/privacy-driver.swift` exists (check `20261109-112616-python3-c66ab770`; the separate `whoami` and console-user commands also exited 0: `20261109-112549-whoami-7e1297b3`, `20261109-112550-stat-7e053a69`).
- `pbcopy` set the synthetic sentinel `FC-CLIPBOARD-SYNTHETIC-20261109` (exit 0, `20261109-112550-python3-204d5f94`). `pbpaste` returned the exact sentinel before and after the driver preflight (exit 0: `20261109-112616-pbpaste-2254a55f`, `20261109-112736-pbpaste-ffcb401a`). This is a same-account clipboard diagnostic only, not an acceptance result or proof of preservation in `secretqa`.
- From the project root, `swift scripts/privacy-driver.swift preflight` exited 0 (`20261109-112626-swift-6b83c66a`) and emitted `PASS GUI input permissions` plus the macOS 14 deprecation warning for `activateIgnoringOtherApps`. The context check identifies both the shell and console user as `sergey`; no app scenario was launched. Repeat the preflight in the test-account console before GUI acceptance.

## Remaining gates

- Log in to the designated standard non-admin account `secretqa` on its own macOS console. Verify that the existing fresh bundle under `$FORGETFULCHAT_OPERATOR_STAGE/` is accessible there; only if the operator proves it is unreachable may the unchanged ZIP be freshly extracted under `/private/tmp`.
- In that console, record the actual driver launch context and preflight output; grant only a permission shown to be missing. Re-run and document the synthetic clipboard preservation diagnostic under `secretqa` before clipboard-sensitive cases.
- Reconcile the harness's `.build/release` input with the archived candidate before claiming candidate coverage. Complete the DOC-02 and DOC-04 reviews recorded in `docs/development/evidence/doc-preflight/20261109/report.md`; DOC-03 remains coordinator-owned.
- Run UI-01..09, REL-01..04, PRIV-01..06, DOC-01..04 against the approved matrix/protocol and store sanitized per-case evidence. All cases and release readiness remain open.
