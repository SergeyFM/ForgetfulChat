# GUI preflight probe — 2026-11-07

## Outcome

The single fresh preflight failed closed with exit code **2**. The driver source was unchanged across the run. This selects the read-only diagnosis branch; the GUI smoke test was not run.

## Bounded preflight

- Source: `scripts/privacy-driver.swift`
- SHA-256 before: `7da856186dc1d59c66e1772990eb0a506983165ebe9a8e4b622301d8d919e1d5`
- SHA-256 after: `7da856186dc1d59c66e1772990eb0a506983165ebe9a8e4b622301d8d919e1d5`
- `python3 scripts/select_sdk.py`: exit 0; selected `/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`. Exact selector diagnostic: `Using MacOSX26.5.sdk: selected MacOSX27.0.sdk needs a SwiftUI macro plugin absent from CLT.`
- Compiled the unchanged source with `swiftc -sdk <selected SDK>` into a temporary directory: exit 0. The compiler emitted the existing `activateIgnoringOtherApps` deprecation warning; no source was edited.
- Ran that compiled binary exactly once with `preflight` (PID 75719).
- Exact output: stdout was empty; stderr was `GUI preflight requires Accessibility and keyboard event access.\n` (the displayed `\n` represents the final newline).
- Actual driver exit: **2**.

The check wrapper captured the actual command, exit and output: `docs/development/checks/20261107-124840-python3-5304a478.json` and `.log`.

## Read-only diagnosis

Two separate Swift probes, each compiled and run from its own temporary executable in the same check/launch context, returned:

- `AXIsProcessTrusted=false` — Accessibility service.
- `CGPreflightPostEventAccess=false` — keyboard event posting (`kTCCServicePostEvent`).

Both probe programs exited 0. TCC unified-log entries for the original driver PID and each probe attribute the responsible application to bundle ID `com.openai.codex`; the app bundle is `/Applications/ChatGPT.app`, with responsible executable `/Applications/ChatGPT.app/Contents/MacOS/ChatGPT`. `defaults read /Applications/ChatGPT.app/Contents/Info CFBundleIdentifier` returned `com.openai.codex`. The original driver's TCC preflight was for `kTCCServiceAccessibility`; the separate probes confirmed `authValue=0` for `kTCCServiceAccessibility` and `kTCCServicePostEvent` respectively.

Sanitized TCC journal evidence (temporary binary paths and user/session identifiers omitted):

```text
privacy-driver PID 75719: service=kTCCServiceAccessibility, preflight=yes, query=1
privacy-driver PID 75719: subject=com.openai.codex; authValue=0, authReason=4
Accessibility probe PID 75793: AXIsProcessTrusted=false; service=kTCCServiceAccessibility; subject=com.openai.codex; authValue=0, authReason=4
PostEvent probe PID 75811: CGPreflightPostEventAccess=false; service=kTCCServicePostEvent; subject=com.openai.codex; authValue=0, authReason=4
```

The diagnosis check is `docs/development/checks/20261107-125025-python3-d5aeaf41.json` / `.log`; the filtered TCC attribution and bundle-ID check is `docs/development/checks/20261107-125159-python3-005000ed.json` / `.log`.

## Host and branch disposition

The live console device owner was `sergey` (uid 501); `launchctl manageruid` returned 501 and `WindowServer` plus `loginwindow` were present. This did not establish that the console user is the designated isolated test login. No app was launched, no TCC setting was changed, no smoke attempt was made, and no local inference request was issued. Since the preflight exited 2, isolated-account smoke readiness was not evaluated and `scripts/gui-smoke.py` was not run.

## Final verification

- `python3 scripts/check_docs.py`: exit 0 (18 requirements, weight 69, 78 acceptance cases); record `docs/development/checks/20261107-125535-python3-cc66c5c2.json` / `.log`.
- `git diff --check`: exit 0; record `docs/development/checks/20261107-125538-git-f5715a02.json` / `.log`.
- Final source hash check: `7da856186dc1d59c66e1772990eb0a506983165ebe9a8e4b622301d8d919e1d5` (`docs/development/checks/20261107-125549-python3-7a0bccb6.json` / `.log`).
- No edits were made to `Sources/`, `scripts/`, `Package.swift`, or `config.json`; no driver fingerprint change. The working tree contains unrelated dirty/untracked project files outside this assignment scope; the final status snapshot is in the hash-check log and was left untouched.

## Operator action and next gate

See [`20261107-preflight-diagnostic.md`](20261107-preflight-diagnostic.md). Do not run the smoke until both authorization checks pass in a new, explicitly approved attempt and the isolated-desktop readiness gate is verified.
