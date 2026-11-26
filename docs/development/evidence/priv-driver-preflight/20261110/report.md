# Privacy driver preflight and GUI smoke diagnosis — 2026-11-10

## Driver preflight

- **Command:** `swift scripts/privacy-driver.swift preflight`
- **Run context:** macOS 26.7.1 (25G241), arm64, Swift 6.4.0; the invoking account matched the active `/dev/console` account. The permission APIs were queried by the Swift driver process executing this command, not by ForgetfulChat.app.
- **Exit code:** `0` (check `20261110-154656-swift-4998825b`, recorded 2026-11-10 15:46:57 +03:00).
- **Accessibility trust (`AXIsProcessTrusted()`):** `true`. The successful result is conditional on both preflight booleans being true; otherwise this script prints a blocked record and exits 2 (`scripts/privacy-driver.swift`, `dispatch`, lines 181–189).
- **Keyboard-event posting (`CGPreflightPostEventAccess()`):** `true`, under the same success condition.
- **Missing permission/session prerequisite:** none observed in this launch context. No grant was requested. This result does not establish the permission state of the separately launched app. The TCC-responsible application identity was not independently captured, so no different grant target is attributed.

## 2026-11-10 GUI smoke diagnosis

Read-only inspection of `docs/development/evidence/gui-smoke/20261110-122930-862140/`:

- `evidence.json`: `status` is `failed`; `failure` is `A setup, GUI, or cleanup command failed. See the last stage in driver.log.`; `app_pid` is `58387`; `elapsed_seconds` is `21.47`; `started_utc` is `20261110-122930-862140`. The record contains no app-side stream-receipt or response-parsing result.
- `driver.log`: the driver reached `WAIT chat reply` and ended with `FAIL chat reply`, after the window, composer, composer readback, and enabled Send stages. The smoke driver implements this stage by polling the app's Accessibility tree for the reply marker (`privacy-driver.swift`, `observe`/`runSmoke`, lines 101–112 and 163–168). Thus the recorded timeout establishes that the marker was not observed through Accessibility before the deadline.
- `mock.log`: records `POST /v1/chat/completions 200`, then `SSE_BODY_SENT` with `775` bytes, SHA-256 `31efcfca5b25feb6658a4fd680b7a4169c30d1a2c94b807841c5ca72800d3c14`, and epoch timestamp `1794313772.242697`. The mock handler writes the SSE payload with `wfile.write(payload)` and then records `SSE_BODY_SENT` (`privacy-mock-server.py`, lines 263–280). This establishes that the mock accepted the request and its server-side body write returned; it does **not** establish that the app received, parsed, or rendered those bytes.

**Conclusion:** the evidence confirms both a successful mock-side response write and an Accessibility observation timeout. It neither proves delivery to the app nor shows that delivery failed. Therefore the timeout cannot be classified as *only* an Accessibility-observation problem, and a transport-delivery failure is not established either. Client-side receipt/stream-completion evidence would be needed to distinguish them; no smoke rerun was performed for this report.
