# GUI smoke receipt — 2026-11-10

Assignment: `gui-smoke-receipt-20261110`\
Run ID: `20261110-131344-169622`\
Classification: **delivery failed** (transport/processing failure category, per the assigned marker rule).

## Minimal diagnostic change

`privacy-driver.swift` now retains the app window AX element and, only when the `chat reply` wait throws, writes a full traversal of that window's accessible nodes (role plus available title, value, description, and help text) to `reply-failure-ax.txt`. It logs the relative path and node count, then rethrows the original failure. `gui-smoke.py` passes the current run's relative evidence directory to the driver. The normal success path is unchanged; the extra file is created only on reply-wait failure. No other source files were changed for this assignment.

## Build and smoke execution

- Release build: `sh scripts/build.sh -c release` — **exit 0**, check `20261110-161235-sh-5660ff94`; record `docs/development/checks/20261110-161235-sh-5660ff94.json`, log `docs/development/checks/20261110-161235-sh-5660ff94.log`. The build completed. The toolchain emitted SDK-selection and missing Command Line Tools search-path warnings; they did not fail the build.
- Smoke command: `python3 scripts/gui-smoke.py` — **exit 1**, check `20261110-161312-python3-b2b63535`; record `docs/development/checks/20261110-161312-python3-b2b63535.json`, log `docs/development/checks/20261110-161312-python3-b2b63535.log`.
- The earlier run for comparison is `docs/development/evidence/gui-smoke/20261110-122930-862140/`. This rerun used the same script-managed temporary app home and loopback mock fixture setup; only the driver argument carrying the run evidence directory changed.
- The app was PID `59928`; `evidence.json` records status `failed`, release SHA-256 `da9d547d21055cf14ec1d72fec3a0f0e127157c8bb2ffb68defd25a8c253d795`, and elapsed time `21.23` seconds.
- Run evidence directory: `docs/development/evidence/gui-smoke/20261110-131344-169622/`.

## Receipt evidence and classification

- `mock.log`: `POST /v1/chat/completions 200`; `SSE_BODY_SENT` records **775 bytes**, SHA-256 `0554d5fd27e5c4194ab1f7992564197b52eca7907d1f77016153649e63b1aba3`. This establishes the mock's server-side write, not client receipt.
- `driver.log` stages: `WAIT app window`, `WAIT composer`, `WAIT composer readback`, `WAIT enabled Send`, `WAIT chat reply`; then `AX_DUMP path=docs/development/evidence/gui-smoke/20261110-131344-169622/reply-failure-ax.txt nodes=53` and `FAIL chat reply`.
- Full on-failure tree: `docs/development/evidence/gui-smoke/20261110-131344-169622/reply-failure-ax.txt` (53 nodes). It contains the synthetic user prompt and an `AXUnknown` node with description `Waiting for response`, but no assistant reply text and no expected marker `PRIVACY_CANARY_ASSISTANT_003`.
- Under the assigned rule, the marker's absence means **delivery failed** in the transport/processing category, despite the recorded mock write. The tree shows the app still waiting at the observation deadline; this evidence does not isolate whether bytes failed to reach the app or the app failed to process/render them. The image portion of the smoke was not reached. No follow-up product fix is included.

## Primary app settings byte identity

The primary settings file (`~/Library/Application Support/ForgetfulChat/config.json`) was not copied into evidence. Before the smoke it was 3,703 bytes with SHA-256 `d255fde280fa39f13b5f50bec45a83b5d52562954b4dcb54734f01be5caf3402`; after the smoke it remained 3,703 bytes with the same SHA-256. The explicit comparison check `20261110-161503-python3-bd8aa1e9` reported `same_bytes_sha256_and_size: true` (record `docs/development/checks/20261110-161503-python3-bd8aa1e9.json`). Thus the primary app settings were byte-identical by size and digest before and after this run.
