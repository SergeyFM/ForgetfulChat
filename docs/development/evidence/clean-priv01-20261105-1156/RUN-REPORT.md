# Clean PRIV-01 operator run — 2026-11-05 ~11:56 (manual, --driver none equivalent)

Coordinator-driven real-app trace run (cua-driver synthetic keyboard/mouse) for the
maintenance stop. This is a REAL-APP run, not a scripted selftest. Evidence preserved
in this directory (mock.log = the privacy-check scratch log, no credential markers).

## Setup
- Mock provider "New provider" saved and verified intact in Settings:
  base URL `http://127.0.0.1:8899/v1`; paths `chat/completions` / `models` /
  `images/generations`; model list response "data envelope"; auth **None** (no token);
  **"Allow non-loopback HTTP" UNCHECKED** (loopback-only); timeouts 30/60/300
  (first-byte/idle/total). Model `mock-chat` (chat: Supported); selected chat model
  `mock-chat`.
- App built 2026-11-05 10:19:30 (current; includes uncommitted harness work + Luna's
  `RealTransportHangTests`; NO production change from fix-priv01-stream-hang — that
  assignment was partial).
- Mock server: `privacy-mock-server.py --port 8899` (PID 97292); log at the
  privacy-check scratch path, copied to `evidence/mock.log`.

## Steps (synthetic input; the clipboard was never touched)
1. Selected "New provider" in Chat 1; `mock-chat` auto-selected (warning cleared).
2. Focused the Chat 1 text area — `AXPress isn't supported on the text area`, so a
   window-local coordinate click was used (scale ~1.75x); blinking cursor confirmed.
3. Typed `Hello from the PRIV-01 clean run` (synthetic keyboard, 32 chars; readback OK).
4. Clicked Send (element #15).

## Result
- App: user bubble visible; "Assistant / New provider · mock-chat" row; spinning
  "Waiting for response" loader + live Stop button.
- `mock.log`: the run's request is the FINAL line `POST /v1/chat/completions 200`.
  The earlier lines are the harness selftest probes (429 / 500 / 200 / 401, image
  generations, asset GETs, `/v1/models`, `/other` 404). **NO asset GETs followed the
  run's POST** => same signature as the >5h hang (20261105-000749): the real transport
  did not deliver the terminal event to `consume()`, so downstream asset GETs never fired.
- Stop clicked twice + 2s wait: still "Waiting for response" (cancellation unverified;
  consistent with the known stream-hang). Run stopped at ~20s, **before** the 30s-idle /
  300s-total watchdog could prove whether the total-timeout backstop fires.

## Verified
- Real-app trace attribution: `mock.log` final line `POST /v1/chat/completions 200`.
- Clipboard: 0 bytes when checked mid-run (read-only `pbpaste`). CORRECTION (from the
  harness verification below): the canary `PRIVACY_PASTEBOARD_BASELINE_PRIV01_CLEAN`
  (40 bytes, SHA-256 358fb8ea) WAS pre-set at run start but was CLEARED by run end
  (0 bytes) — the pasteboard check FAILED (before/after differ), although no canary
  label leaked (canary scan CLEAN). The app's streaming path or the quit flow is the suspect.
- Config integrity: Settings shows the mock provider fully intact (base URL, paths,
  model `mock-chat` Supported, auth None, non-loopback unchecked, timeouts 30/60/300).
- Teardown: mock server (PID 97292) SIGTERM'd and gone; port 8899 free.

## Finding
The stream-hang **reproduced** on the current build. `fix-priv01-stream-hang` was
**partial** (no production change; its regression tests pass but do not reproduce the
real hang). Root cause remains unestablished — see `docs/development/RESUME.md`.

## Harness verification (privacy/20261105-085607-priv01)
The harness (proc_44dda79de740) completed with status=failed exit=1. Verified results:
- **Config restoration PASSED** (independently confirmed): the real config
  `~/Library/Application Support/ForgetfulChat/config.json` SHA-256 = d255fde2
  (byte-identical baseline).
- **Canary pre-set but CLEARED**: `PRIVACY_PASTEBOARD_BASELINE_PRIV01_CLEAN` (40 bytes,
  358fb8ea) present at run start (pasteboard-before), empty at run end (pasteboard-after,
  0 bytes). Pasteboard check FAILED (before/after differ); canary labels did NOT leak
  (canary-results.tsv all MISS except the allowed attachment).
- **Mock selectors PASSED**; scratch/app diff EMPTY; support diff EMPTY; canary scan CLEAN.
- **Trace: 0 attributed lines** (fs_usage.txt empty — a limitation; no app file ops captured).

The `status=failed` is driven by the pasteboard change (canary cleared) and the empty
trace; the config restoration (the maintenance stop's core requirement) PASSED and was
independently verified.
