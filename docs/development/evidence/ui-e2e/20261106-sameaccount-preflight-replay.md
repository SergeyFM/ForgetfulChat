# Same-account UI-09 lifecycle replay — 2026-11-06

**Outcome: blocked before app launch; no lifecycle scenario ran.** This is not a UI-09 or PRIV-04 pass. Same-account results are component evidence only; UI-09/PRIV-04 release acceptance remains open pending the isolated-account privacy protocol.

## Preflight

- Driver compile: `swiftc -O scripts/privacy-driver.swift -o .build/privacy-driver-ui-e2e` — exit 0; check `20261106-204700-swiftc-8f9e2b77`. The compiler emitted the existing macOS 14 deprecation warning for `activateIgnoringOtherApps`.
- Attempt 1: `.build/privacy-driver-ui-e2e preflight` — exit 2; check `20261106-204732-privacy-driver-ui-e2e-68cfffc2`; exact output: `GUI preflight requires Accessibility and keyboard event access.`
- Attempt 2: same command — exit 2; check `20261106-204930-privacy-driver-ui-e2e-7cdbbd28`; exact output: `GUI preflight requires Accessibility and keyboard event access.` The attempts were 118 seconds apart. The driver reports the Accessibility and keyboard-event requirements together, so it does not identify which grant is still missing.
- Both permitted attempts were used. No third attempt, app launch, or app-directed GUI input was made. The current driver has no lifecycle E2E subcommand; because preflight did not pass, no test-only driver edit was made.

## App and data state

- A read-only probe observed the main account's regular, non-symlink ForgetfulChat support directory containing only `config.json`. The file was not opened or modified, and no byte count or SHA-256 was taken in this replay: the explicit set-aside was not started because the preflight gate failed.
- `.build/release/ForgetfulChatApp` was not launched. There is no runtime bundle observation, app PID, app exit code, alert/button observation, or close/quit scenario result.
- No app settings were changed. No local inference or real network request was made. There was no app exit, so post-exit session-file verification is not applicable; the pre-launch listing showed no files other than `config.json`.
- No `Sources/`, `Package.swift`, or privacy-driver source edit was made. No GUI-smoke attempt was reserved; its source fingerprint was not changed by this replay.

## Raw checks

Full captured output is in the check logs named above. Final documentation checks: `python3 scripts/check_docs.py` — exit 0, check `20261106-205134-python3-98734e66`; `git diff --check` — exit 0, check `20261106-205135-git-a5251160`.

The builder check `20261106-204959-sh-69bc4162` ran `sh -n scripts/privacy-driver.swift` and exited 2 because a shell parser was mistakenly applied to Swift source; this is not a valid Swift syntax check and does not supersede the successful `swiftc` compile.
