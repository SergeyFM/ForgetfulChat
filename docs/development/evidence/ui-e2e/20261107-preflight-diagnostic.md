# GUI preflight diagnosis — 2026-11-07

## Finding

The preflight exited 2 because **both** checks are false in the launch context:

- `AXIsProcessTrusted()` → `false` (`kTCCServiceAccessibility`).
- `CGPreflightPostEventAccess()` → `false` (`kTCCServicePostEvent`).

For the driver PID, unified TCC logs identify the responsible application as bundle ID `com.openai.codex`, app bundle `/Applications/ChatGPT.app`, executable `/Applications/ChatGPT.app/Contents/MacOS/ChatGPT`. The temporary `privacy-driver` binary is not the responsible app and must not be added as a persistent grant target. The two checks were run as separate temporary probes; both TCC results were `authValue=0`.

## Precise operator instruction

In the relevant GUI login, open **System Settings → Privacy & Security → Accessibility** and authorize **ChatGPT** (`com.openai.codex`, `/Applications/ChatGPT.app`)—not the temporary driver binary. Ensure the Accessibility authorization is enabled and approve the separate keyboard-event posting (`PostEvent`) authorization for ChatGPT when macOS requests it. These are distinct TCC services even though Apple documents both in the Accessibility privacy pane. Fully quit and relaunch ChatGPT after changing permissions if macOS asks. Before any GUI smoke attempt, verify `AXIsProcessTrusted()` and `CGPreflightPostEventAccess()` independently and require both to return `true`; then verify the designated isolated account and the complete smoke-readiness checklist. No grant, app launch, or further preflight was performed as part of this diagnosis.

Apple reference for the UI mapping and distinct services: [Apple Developer Forums, AXIsProcessTrusted returns wrong value in macOS Ventura](https://developer.apple.com/forums/thread/727984). Apple API reference: [CGPreflightPostEventAccess](https://developer.apple.com/documentation/coregraphics/cgpreflightposteventaccess()).

## Evidence

- Original one-run preflight and source hashes: `docs/development/checks/20261107-124840-python3-5304a478.json` / `.log`.
- Separate temporary probes: `docs/development/checks/20261107-125025-python3-d5aeaf41.json` / `.log`.
- TCC attribution, service results and app bundle-ID confirmation: `docs/development/checks/20261107-125159-python3-005000ed.json` / `.log`.
- Sanitized run summary: [`20261107-preflight-probe.md`](20261107-preflight-probe.md).
