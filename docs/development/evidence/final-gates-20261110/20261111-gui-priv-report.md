# GUI and privacy acceptance report — slice 1

## Candidate and host

- Candidate: `0.1.0-dev.20261110`
- Executable SHA-256: `67c3a0edb106b8ec17d9c3f4172e22ecad7eaba67cb1c8df6ac66357995ac022`
- Release ZIP SHA-256: `d84cb9cd24b3cd500a91ec96e5a357f45b76ae74358e8d6464fbfe4f943f7cd3`
- Host: active macOS console host, macOS `26.7.1` (`25G241`), `arm64`; Swift `6.4`; UID `501` (host name withheld)
- Date: `2026-11-11` MSK. UI-01 attempt interval was not captured exactly; a timestamp check during the session was `01:52:01` MSK.
- Preflight source: `docs/development/handoffs/gui-priv-acceptance-20261111b.json` (existing preflight; not repeated). Recorded permission probe: `AXIsProcessTrusted=true`, `CGPreflightPostEventAccess=true` in a Swift subprocess; in-driver permission values not directly observable. Functional exploratory CUA launch/create/type/readback/quit-confirmation was demonstrated.
- Scope: UI-01–UI-09 only. PRIV-01–PRIV-06 and REL-03 are reserved for slice 2.
- Evidence root: temporary per-case homes and sanitized repo-relative artifact references only; personal paths and credential values are omitted.

## Per-case evidence

### UI-01 — R-01, R-17

- Date/time: 2026-11-11 MSK; exact interval not captured (timestamp check during session: 01:52:01 MSK).
- Build hash: executable SHA-256 above; candidate bundle `0.1.0-dev.20261110`.
- OS/architecture/toolchain: macOS 26.7.1 (25G241), arm64, Swift 6.4.
- Attempt: one run; fresh temporary home. `Library/Application Support/ForgetfulChat` was created and verified present before launch; no settings were seeded (the case explicitly tests no-config startup).
- Launch command: `open -n --env HOME=<temporary-home> --env CFFIXED_USER_HOME=<temporary-home> release/0.1.0-dev.20261110/ForgetfulChat.app` (LaunchServices pattern from `scripts/privacy-check.sh:799-822`).
- Exact observed UI steps: launched the release bundle; created a chat using **New Chat**; entered unique canary `FC_UI01_CANARY_20261111_9C41` in the composer and confirmed it by accessibility readback; pressed Cmd-Q; selected **Quit** in the unsaved-draft confirmation.
- Exit/result: LaunchServices request exit 0; app process was absent after confirming Quit. App process exit status was not captured. **Partial / incomplete.**
- Expected vs actual: expected welcome/setup state, send-disabled empty composer, single main window, valid minimum-size layout, and clean quit. Actual: app window and New Chat/Settings controls were visible; New Chat/composer worked; quit confirmation appeared and process exited. Welcome wording, setup action, no-endpoint Send state, minimum-size resize, and single-window count were not independently verified.
- Tree/metadata and canary result: prelaunch target directory existed (mode 0700, size 64); post-exit target directory remained with mode 0700 and size 64 and no child entries. Before/after metadata files were captured; no during snapshot was captured. Post-exit scan covered three temporary-home files and seven raw/UTF-8/UTF-16LE/UTF-16BE/Base64 encodings; zero canary hits. Captured LaunchServices stdout/stderr file was empty (0 bytes); app-internal stdout/stderr was not separately captured.
- Artifacts: temporary-home `before.json`, `after.json`, `launch.out`; sanitized case trace in `20261111-gui-priv-trace.md`.
- Limitations: missing during snapshot, no captured app exit status, and unverified resize/setup/empty-send/single-window assertions prevent a pass.
- Next action: rerun UI-01 once with a during snapshot and explicit assertion checks if the integration owner authorizes the remaining attempt; otherwise retain as incomplete.

### UI-02 — R-02

- Date/time: 2026-11-11 MSK; cleanup/result check observed at 02:12:30 MSK. Exact launch/UI timestamps were not captured.
- Build hash: executable SHA-256 above; candidate bundle `0.1.0-dev.20261110`.
- OS/architecture/toolchain: macOS 26.7.1 (25G241), arm64, Swift 6.4.
- Attempts: two starts, neither completed the acceptance flow. Attempt 1 used a shell invocation where the temporary-home variables were unavailable to the later LaunchServices command; `open` returned 0 but the home was not verified, the mock server failed to start, and no UI assertions or canary were attempted. The app was immediately quit. Attempt 2 used a fresh verified temporary home; its Application Support directory existed before the synthetic fixture was seeded. The local mock port probe succeeded; the fixture config SHA-256 was `adf3f968217e45822ce8a77eff48bdd1340fb225f655f6dbc787861656adefee`.
- Launch command (attempt 2): `open -n --env HOME=<temporary-home> --env CFFIXED_USER_HOME=<temporary-home> release/0.1.0-dev.20261110/ForgetfulChat.app` via LaunchServices. `open` exit 0; PID 85367 recorded. Attempt 1 also returned `open` exit 0, but is invalid because its target home was not verified.
- Exact observed UI steps: attempt 2 displayed the app window; no chat was created and no content/canary was entered. Pressed Cmd-Q; a fresh accessibility capture found no on-screen app window, and `pgrep` confirmed the app process was absent. The local mock process was stopped.
- Exit/result: app process absent after quit; case **partial / incomplete**. No acceptance interaction was exercised.
- Expected vs actual: expected sidebar add/select/rename/delete by keyboard and mouse while a slow local mock stream is active, with selection/draft stability, delete confirmation, task cancellation, and usable focus. Actual: startup window only; none of the sidebar/stream assertions were tested.
- Tree/metadata: attempt 2 had one config entry before, during, and after; before/during and during/after snapshots were equal, with the same config hash. Launch stdout/stderr files were each 0 bytes. Mock stdout was 11 bytes, mock stderr 0 bytes, and no mock log file was created. No canary was generated, so post-exit content search was not run. Attempt 1 lacks valid before/during/after snapshots.
- Artifacts: sanitized temporary case-02 attempt-2 root: `before.json`, `during.json`, `after.json`, `config.json`, `launch.out`, `launch.err`, `open.exit`, `app.pid`, `mock.stdout`, `mock.stderr`; no repository-relative copy was retained.
- Limitations: no unique session canary, no UI acceptance actions, and no post-exit canary scan. Attempt 1 did not establish the app home and cannot support a privacy comparison; no user-home contents were inspected. A tool-generated accessibility response exposed a local profile path in its `elements_file` metadata; the value is redacted and is not reproduced or used as an artifact.
- Next action: no further attempt under this assignment’s two-start ceiling; retain as incomplete. A future authorized assignment must explicitly grant a new attempt before rerunning UI-02, then continue UI-03–UI-09 serially.

### UI-03 — R-05

- Date/time: not run.
- Build hash: candidate executable SHA-256 above.
- OS/architecture/toolchain: target host macOS 26.7.1 (25G241), arm64, Swift 6.4; no UI-03 run evidence.
- Exact steps/command: no attempt started; no temporary home, fixture, canary, or launch used.
- Exit/result: N/A — not run; no product result claimed.
- Expected vs actual: expected native/tagged thought stream, manual disclosure override, two-second terminal auto-collapse only without override, and accessible partial thought. Actual: unobserved.
- Artifacts: none; trace placeholder in `20261111-gui-priv-trace.md`.
- Limitations: not yet attempted in this slice.
- Next action: run once with a fresh temporary home, synthetic fixture and local mock; verify timing and manual override, capture snapshots.

### UI-04 — R-06

- Date/time: not run.
- Build hash: candidate executable SHA-256 above.
- OS/architecture/toolchain: target host macOS 26.7.1 (25G241), arm64, Swift 6.4; no UI-04 run evidence.
- Exact steps/command: no attempt started; no temporary home, fixture, canary, or launch used.
- Exit/result: N/A — not run; no product result claimed.
- Expected vs actual: expected legible Markdown blocks, horizontally scrollable table/code, exact keyboard Copy, no automatic external requests, and accessible labels/focus including VoiceOver. Actual: unobserved.
- Artifacts: none; trace placeholder in `20261111-gui-priv-trace.md`.
- Limitations: not yet attempted in this slice.
- Next action: run once with a fresh temporary home and synthetic fixture; exercise keyboard and VoiceOver checks, and capture snapshots.

### UI-05 — R-09

- Date/time: not run.
- Build hash: candidate executable SHA-256 above.
- OS/architecture/toolchain: target host macOS 26.7.1 (25G241), arm64, Swift 6.4; no UI-05 run evidence.
- Exact steps/command: no attempt started; no temporary home, fixture, canary, or launch used.
- Exit/result: N/A — not run; no product result claimed.
- Expected vs actual: expected main-window file drop, accepted/rejected mixed inputs, removable chips, transformation notes/per-file errors, and no displayed or retained source paths. Actual: unobserved.
- Artifacts: none; trace placeholder in `20261111-gui-priv-trace.md`.
- Limitations: not yet attempted in this slice.
- Next action: run once using synthetic files only, a fresh temporary home, and a unique canary; capture snapshots and privacy scan.

### UI-06 — R-10

- Date/time: not run.
- Build hash: candidate executable SHA-256 above.
- OS/architecture/toolchain: target host macOS 26.7.1 (25G241), arm64, Swift 6.4; no UI-06 run evidence.
- Exact steps/command: no attempt started; no temporary home, fixture, canary, or launch used.
- Exit/result: N/A — not run; no product result claimed.
- Expected vs actual: expected provider/image advanced tabs, masking/reveal, redacted preview, explicit discovery, no unsolicited test/discovery, and adjacent validation. Any billable test is excluded unless explicitly authorized with a local mock. Actual: unobserved.
- Artifacts: none; trace placeholder in `20261111-gui-priv-trace.md`.
- Limitations: not yet attempted in this slice; no live endpoint or credentials are to be used.
- Next action: run once with synthetic settings and deterministic local mock only; verify settings interactions and explicit discovery behavior.

### UI-07 — R-11

- Date/time: not run.
- Build hash: candidate executable SHA-256 above.
- OS/architecture/toolchain: target host macOS 26.7.1 (25G241), arm64, Swift 6.4; no UI-07 run evidence.
- Exact steps/command: no attempt started; no temporary home, fixture, canary, or launch used.
- Exit/result: N/A — not run; no product result claimed.
- Expected vs actual: expected light/dark/system live preview and rollback, missing-font fallback, readability at largest sizes, and correct Save/Cancel without restart. Actual: unobserved.
- Artifacts: none; trace placeholder in `20261111-gui-priv-trace.md`.
- Limitations: not yet attempted in this slice.
- Next action: run once with a fresh home and synthetic fixture; verify preview/rollback and layout, then capture snapshots.

### UI-08 — R-13

- Date/time: not run.
- Build hash: candidate executable SHA-256 above.
- OS/architecture/toolchain: target host macOS 26.7.1 (25G241), arm64, Swift 6.4; no UI-08 run evidence.
- Exact steps/command: no attempt started; no temporary home, fixture, canary, or launch used.
- Exit/result: N/A — not run; no product result claimed.
- Expected vs actual: expected IME marked-text commit without send; Enter/Shift+Enter, Esc, Cmd+N, Cmd+, and focus traversal; empty Send disabled and VoiceOver actions available. Actual: unobserved.
- Artifacts: none; trace placeholder in `20261111-gui-priv-trace.md`.
- Limitations: not yet attempted in this slice; live IME sequence and VoiceOver remain operator-dependent.
- Next action: run once with synthetic data; use a real IME marked-text sequence and VoiceOver if available, recording any missing host prerequisite precisely.

### UI-09 — R-17

- Date/time: not run.
- Build hash: candidate executable SHA-256 above.
- OS/architecture/toolchain: target host macOS 26.7.1 (25G241), arm64, Swift 6.4; no UI-09 run evidence.
- Exact steps/command: no attempt started; no temporary home, fixture, canary, or launch used.
- Exit/result: N/A — not run; no product result claimed.
- Expected vs actual: expected common close/quit coordinator behavior from Settings, draft-only, busy, and idle states; Cancel preserves state; Confirm terminates all tasks; preference persists only on explicit save/confirmation. Actual: unobserved.
- Artifacts: none; trace placeholder in `20261111-gui-priv-trace.md`.
- Limitations: not yet attempted in this slice.
- Next action: run once with a fresh temporary home and synthetic fixture; test each state and compare settings before/after.

## Slice 3 closeout — REL-03 and privacy execution status

### REL-03 — R-15, fresh-extract launch smoke

- Date/time: 2026-11-11, seven timestamped live samples from 02:33:24 through 02:33:30 MSK (+03:00).
- Candidate/build: `0.1.0-dev.20261110`; executable SHA-256 `67c3a0edb106b8ec17d9c3f4172e22ecad7eaba67cb1c8df6ac66357995ac022`; release ZIP SHA-256 `d84cb9cd24b3cd500a91ec96e5a357f45b76ae74358e8d6464fbfe4f943f7cd3`.
- OS/architecture/toolchain: macOS 26.7.1 (25G241), arm64, Swift 6.4.
- Exact steps: verified the ZIP SHA-256 before fresh extraction; launched the extracted app via LaunchServices; recorded seven one-second timestamped live samples, each with one matching PID; sent Cmd-Q; verified the app process was absent; ran `codesign --verify --deep --strict` on the extracted app after quit.
- Exit/result: **Pass** for REL-03. The ZIP digest matched both before extraction and after the smoke; the post-quit process-absence and deep-strict signature verification command exited 0. The LaunchServices launch was confirmed; its numeric command exit and the app's process exit status were not retained in the handoff.
- Expected vs actual: expected a fresh-extracted candidate to launch, remain live for at least five seconds, quit cleanly, and retain a valid signature. Actual: all seven live samples were recorded over six seconds, followed by verified process absence and successful signature verification.
- Artifacts: verified run details are recorded in `docs/development/handoffs/gui-priv-privrel-20261111d.json`; the exact temporary extraction path is not reproduced.
- Limitations: tested only on the listed macOS arm64 host; no Intel or minimum-macOS coverage is claimed. This release smoke is not privacy-trace evidence.
- Next action: complete the remaining privacy cases; no REL-03 rerun is requested.

### PRIV-01 through PRIV-03 — execution status

At this finish-up checkpoint these cases had not been run and no privacy outcome was claimed for it. PRIV-01 was subsequently executed in slice 4 as a partial run — see the PRIV-01 evidence block below and the trace manifest slice-4 row. PRIV-02 was subsequently executed in slice 4 as a partial run — see the PRIV-02 evidence block below and the trace manifest slice-4 row. PRIV-03 remains not run at this checkpoint.

## Slice 4 — PRIV-01 execution

### PRIV-01 — R-12, RAM-only session without app-controlled writes

- Date/time: 2026-11-11 MSK; session window 03:43:09 through 04:04:11 (+03:00).
- Build hash: executable SHA-256 `67c3a0edb106b8ec17d9c3f4172e22ecad7eaba67cb1c8df6ac66357995ac022`; candidate bundle `0.1.0-dev.20261110`; release ZIP SHA-256 `d84cb9cd24b3cd500a91ec96e5a357f45b76ae74358e8d6464fbfe4f943f7cd3`.
- OS/architecture/toolchain: macOS 26.7.1 (25G241), arm64, Swift 6.4.
- Canary: `FC_PRIV01B_CANARY_20261111_659E` (fresh; prior canaries not reused).
- Launch: fresh verified temporary home; only `scripts/fixtures/gui-smoke-settings.json` seeded (SHA-256 `adf3f968217e45822ce8a77eff48bdd1340fb225f655f6dbc787861656adefee`; credential-like fields `providers[].auth.secret` and `imageProvider.auth.secret` inspected by key only, values redacted); deterministic local mock on 127.0.0.1:8899; LaunchServices `open -n --env` per `scripts/privacy-check.sh:799-822`; keyboard input only, clipboard untouched.
- Trace: `fs_usage` capture started before the first launch; raw stream written to a local file and not read back during the run; after quit, filtered to known app PIDs — 2 lines, 0 matches for the configured write-operation keywords; raw file deleted after filtering, so its total line count is unavailable. The app descendant process tree was not separately captured; descendant coverage is not claimed as exhaustive.
- Scenario executed: Chat 1 sent to the deterministic mock; the mock response rendered a Thought disclosure plus code/file/image-related text; Chat 2 existed with an unsent draft. Not proven: separate native-vs-tag thoughts, a pending attachment, an explicit image-generation UI action, and a detected file card.
- Exit: normal Cmd-Q; app PIDs 14020/14475, mock PID 13997, and trace wrapper PID 14005 verified absent; TCP 127.0.0.1:8899 closed.
- Post-exit: seeded config SHA-256 unchanged; Application Support manifests before restart and after exit compared equal (top-level JSON lists, 2 entries each).
- Restart: relaunched once under the isolated home; empty Welcome screen with no chat content (session content not restored); closed via Cmd-Q.
- Canary search: seven forms (raw, UTF-8, UTF-16LE, UTF-16BE, Base64 of each) across captured case files and Application Support, excluding the intentional synthetic source input and the source fixture — 0 hits.
- Artifacts: sanitized case-root artifacts including `filtered-trace.txt` (isolated case root; local home paths withheld); operator-local run-state file is not a project artifact. Handoffs: `docs/development/handoffs/gui-priv-p01-20261111f.json` (launch-only attempt: clean snapshots, fixture unchanged, 2,897 app-PID trace lines, 0 write-keyword matches — launch mechanics only, not scenario evidence) and `docs/development/handoffs/gui-priv-p01b-20261111g.json` (executed run + cleanup).
- Expected vs actual: expected no app-controlled content writes during runtime or after exit, byte-identical seeded config, and empty reopen. Actual: 0 write-keyword trace matches, config hash unchanged, restart manifests equal, reopen empty, canary found nowhere — supporting the observation, but the full before/during/after comparison is incomplete (see limitations).
- Result: **Incomplete.** Limitations: (1) no genuine pre-first-launch manifest — the recorded baseline was captured after the initial scenario had already exited; (2) unverified UI sub-steps: native-vs-tag thought distinction, pending attachment, explicit image-generation action, detected file card; (3) raw trace total line count not preserved; (4) app descendant process tree not separately captured.
- Next action: if the integration owner authorizes, rerun once with a pre-first-launch manifest captured before the initial launch and full sub-step coverage; otherwise retain as incomplete with these limitations.

## Slice 4 append — PRIV-02 partial run

### PRIV-02 — R-12, ephemeral asset policy across provider paths

- Date/time: 2026-11-11 MSK; run window 05:04:44–05:21:03 (+03:00); recovery and post-exit verification 05:26:57–06:01:33 (+03:00).
- Build hash: executable SHA-256 `67c3a0edb106b8ec17d9c3f4172e22ecad7eaba67cb1c8df6ac66357995ac022`; candidate bundle `0.1.0-dev.20261110`.
- OS/architecture/toolchain: macOS 26.7.1 (25G241), arm64, Swift 6.4.
- Canary: `FC_PRIV02_CANARY_20261111_AD77` (fresh; prior canaries not reused).
- Launch: fresh verified temporary home; only `scripts/fixtures/gui-smoke-settings.json` seeded (SHA-256 `adf3f968217e45822ce8a77eff48bdd1340fb225f655f6dbc787861656adefee`; credential-like fields `providers[].auth.secret` and `imageProvider.auth.secret` inspected by key only, values redacted); deterministic local mock on 127.0.0.1:8899; `fs_usage` capture started before the first launch with the raw stream written to a local file and not read back during the run; LaunchServices `open -n --env`; keyboard input only, clipboard untouched.
- Pre-first-launch manifest: captured BEFORE the initial launch (top-level JSON list, 2 entries) — closing the gap that limited the PRIV-01 run.
- Trace: the raw fs_usage stream was lost before PID filtering (established during recovery); the surviving partial filter includes unrelated processes, so its write-keyword result is non-conclusive. Raw/filtered/write-keyword counts: unavailable. No no-write conclusion is drawn from the trace.
- Scenario executed: reached Provider settings and Image settings via keyboard. 0 of 5 required sub-paths verified: discovery — unverified; signed image URL — unverified; file URL Save canceled — unverified; 401/500 error echo — unverified; oversized/chunked download — unverified.
- Exit: normal Cmd-Q; app PID 22200, trace wrapper/child PIDs 22127/22128, mock PID 22129 verified absent; TCP 127.0.0.1:8899 closed.
- Post-exit (recovery run): post-exit Application Support manifest (top-level JSON list, 2 entries) compared equal to the pre-first-launch manifest; seeded config SHA-256 unchanged (`adf3f968217e45822ce8a77eff48bdd1340fb225f655f6dbc787861656adefee`).
- Canary search: seven forms (raw, UTF-8, UTF-16LE, UTF-16BE, Base64 of each) across 8 captured case files and Application Support, excluding the intentional synthetic source input and the source fixture — 0 hits.
- Artifacts: isolated case-root artifacts (sanitized); local home paths withheld. Handoffs: `docs/development/handoffs/gui-priv-p02-20261111i.json` (executed run + cleanup) and `docs/development/handoffs/gui-priv-p02rec-20261111j.json` (recovery + post-exit verification).
- Expected vs actual: expected ephemeral policy demonstrated across the five sub-paths with no cache/cookie/temp/body log. Actual: sub-paths unverified; manifests, config hash and canary clean for the executed part (settings navigation); trace no-write observation unverified because the raw stream was lost.
- Result: **Incomplete.** Limitations: (1) 0 of 5 sub-paths verified — Provider and Image settings reached, but no sub-path action could be established by keyboard-only input; (2) raw fs_usage stream lost before PID filtering — no no-write conclusion from the trace; (3) mock endpoint-surface recon not completed in this checkpoint.
- Next action: a targeted endpoint-driven retry after deterministic-mock endpoint recon, or retain as incomplete with these limitations; then PRIV-03.

## Case matrix

| Case | Requirement | Slice-1 result |
|---|---|---|
| UI-01 | R-01, R-17 | Partial / incomplete — one attempt; see evidence block |
| UI-02 | R-02 | Partial / incomplete — two starts; second verified temporary-home setup, launch, and quit only; no acceptance interaction or canary |
| UI-03 | R-05 | Not run |
| UI-04 | R-06 | Not run |
| UI-05 | R-09 | Not run |
| UI-06 | R-10 | Not run |
| UI-07 | R-11 | Not run |
| UI-08 | R-13 | Not run |
| UI-09 | R-17 | Not run |
| PRIV-01 | R-12 | Incomplete — scenario partially executed (slice 4); see PRIV-01 evidence block |
| PRIV-02 | R-12 | Partial — verified: 429 and 500 error echoes, normal response with file/image cards, chunked request (HTTP 200 + `SSE_BODY_SENT`; UI completion unclear), and slow response. Unverified/absent: file-URL Save canceled, oversized byte limit, discovery probe, signed-URL/asset GET. Trace limitation: wide-mode `fs_usage` has no PID field; no no-write conclusion. See final runs o+p continuation. |
| PRIV-03 | R-12 | Not run in this checkpoint — no privacy evidence collected |
| PRIV-04 | — | pending — slice 2 |
| PRIV-05 | — | pending — slice 2 |
| PRIV-06 | — | pending — slice 2 |
| REL-03 | R-15 | Pass — verified fresh-extract smoke recorded above |

## Remaining operator-only items

- Separate-login coverage was not part of this slice and remains unverified; run only under a separately approved console account.
- UI-04/UI-08 VoiceOver and live IME sequence require explicit operator interaction; record host-specific gaps rather than inferring results.
- Any UI-06 billable/live-provider check is excluded; this slice is restricted to deterministic local mocks and synthetic settings.

## Documentation gate

- Command: `python3 scripts/check_docs.py`
- Exit: 0 (passed) — check ID `20261111-021540-python3-7e676a0e`.
- Result/artifacts: `PASS: 18 requirements, weight 69, 78 acceptance cases, four full-label diagram pairs, local documentation links and measured usage views.` Log: `docs/development/checks/20261111-021540-python3-7e676a0e.log`; record: `docs/development/checks/20261111-021540-python3-7e676a0e.json`. Documentation consistency only; this does not imply app behavior or privacy verification.

### Slice-3 documentation gate

- Command: `python3 scripts/check_docs.py`
- Exit: 0 (passed) — check ID `20261111-025333-python3-ecf02413`.
- Result/artifacts: `PASS: 18 requirements, weight 69, 78 acceptance cases, four full-label diagram pairs, local documentation links and measured usage views.` Log: `docs/development/checks/20261111-025333-python3-ecf02413.log`; record: `docs/development/checks/20261111-025333-python3-ecf02413.json`. Documentation consistency only; this does not imply app behavior or privacy verification.

### Slice-4 documentation gate

- Command: `python3 scripts/check_docs.py`
- Exit: 0 (passed) — check ID `20261111-061834-python3-e4009ec5`.
- Result/artifacts: `PASS: 18 requirements, weight 69, 78 acceptance cases, four full-label diagram pairs, local documentation links and measured usage views.` Log: `docs/development/checks/20261111-061834-python3-e4009ec5.log`; record: `docs/development/checks/20261111-061834-python3-e4009ec5.json`. Documentation consistency only; this does not imply app behavior or privacy verification.
- This entry validates the Slice-4 PRIV-01 and PRIV-02 evidence edits.

### Slice-4 documentation gate — PRIV-02 run l

- Exit: 0 (passed) — check ID `20261111-074507-python3-0f8489ea`.
- Result/artifacts: `PASS: 18 requirements, weight 69, 78 acceptance cases, four full-label diagram pairs, local documentation links and measured usage views.` Documentation consistency only; no app behavior or privacy verification is implied. Log: `docs/development/checks/20261111-074507-python3-0f8489ea.log`; record: `docs/development/checks/20261111-074507-python3-0f8489ea.json`.

## Slice 4 append — PRIV-02 retry (endpoint-driven, run l)

### PRIV-02 — R-12, endpoint-driven retry (recording-only continuation)

- Build hash: executable SHA-256 `67c3a0edb106b8ec17d9c3f4172e22ecad7eaba67cb1c8df6ac66357995ac022`; candidate bundle `0.1.0-dev.20261110`.
- OS/architecture/toolchain: macOS 26.7.1 (25G241), arm64, Swift 6.4.
- Canary: `FC_PRIV02R_CANARY_20261111_3B2C`.
- Run context: the earlier run used a fresh temporary home, only the approved settings fixture (SHA-256 `adf3f968217e45822ce8a77eff48bdd1340fb225f655f6dbc787861656adefee`), deterministic mock on 127.0.0.1:8899, pre-first-launch manifest, and `fs_usage` started before launch. Keyboard input only; clipboard untouched. This append records the post-run evidence work; no new app launch occurred in this step.
- Mock request log: GET `/__health` 200 ×1; POST `/v1/chat/completions` 200 ×1 and 429 ×4; `SSE_BODY_SENT` ×1; no other request groups.
- GUI observation: the canary response rendered with file/image cards; Save was unconfirmed; error/stream rendering was unattributed to a specific scenario.

| Sub-path | Status | Concrete evidence |
|---|---|---|
| Discovery | UNVERIFIED | No GET `/v1/models` in the request log. |
| Signed image URL | UNVERIFIED-FETCH | Image card rendered, but no GET `/assets/img-NEXT.png` in the request log. |
| File URL Save canceled | UNVERIFIED | No file-card save action was confirmed and no GET `/assets/file-NEXT.txt` was logged. |
| 401/500 error echo | PARTIAL | Four POST `/v1/chat/completions` 429 responses were logged; GUI attribution is unverified and no 500 was sent. |
| Chunked/slow | UNVERIFIED | Neither `PRIVSCN-CHUNKED` nor `PRIVSCN-SLOW` was sent. The single `SSE_BODY_SENT` belongs to the logged normal 200 group, not these cases. |
| Oversized | UNVERIFIED | `big.bin` is an auxiliary endpoint, not referenced by chat frames; no oversized request was sent. |

- Manifests: pre-first-launch and post-exit JSON compare exactly equal (5 entries each; no additions, removals, or metadata changes).
- Config: seeded config SHA-256 unchanged at `adf3f968217e45822ce8a77eff48bdd1340fb225f655f6dbc787861656adefee`.
- Canary scan: 10 regular case-root/Application Support files; no separate typed-source file was present in the scanned set, and the source fixture was excluded. Per-form occurrence counts: raw 0; UTF-8 0; UTF-16LE 0; UTF-16BE 0; Base64-UTF8 0; Base64-UTF16LE 0; Base64-UTF16BE 0.
- Trace: raw 2,598,590 lines; PID-filtered 0; write-keyword matches 0; PID-field violations in the filtered output 0. `pids.txt` contained only app PID 24195 (no descendants), so the filter used that recorded PID only; zero matching lines means no attributed filesystem activity was captured for it. `fs_usage-filtered.txt` and `fs_usage-counts.txt` were flushed before the raw trace was deleted. Descendant trace coverage is unavailable.
- Exit: app PID 24195, mock PID 24147, and trace PIDs 24177/24179 were absent on recheck; TCP 127.0.0.1:8899 had no listener.
- Limitations: scenario steps e–f were not sent before finish-up; Save was unconfirmed. The trace filter contains no app-PID lines and `pids.txt` has no descendant set, so no no-write conclusion is drawn from this trace.

## Slice 4 append — PRIV-02 continuation (runs o+p, hot-state recovery)

### Final PRIV-02 result

- **Outcome: Partial.** This is a recording-only continuation: no app launch and no scenario sends were performed in this recording step. Earlier run-l/run-o/run-p GUI and mock evidence is consolidated below; handoffs: `gui-priv-p02f-20261111o.json` and `gui-priv-p02p-20261111p.json`. The run-r evidence handoff is `gui-priv-p02q2-20261111r.json`.

| Sub-path | Final status | Evidence and limits |
|---|---|---|
| Discovery probe | UNVERIFIED / ABSENT | No GET `/v1/models` appears in the run-l/o/p mock logs; discovery was not observed. |
| Signed image URL fetch | UNVERIFIED / ABSENT FROM MOCK LOG | File/image cards rendered in runs l/o, but there is no GET `/assets` in the mock logs. A signed-URL fetch as a distinct behavior is not established. |
| File URL Save canceled | UNVERIFIED | File cards rendered in l/o/p. Keyboard Save attempts did not establish a save panel, cancellation, destination creation, or file GET. |
| HTTP 401 error echo | UNVERIFIED | No 401 scenario was sent. |
| HTTP 429 error echo | VERIFIED | Run l: four 429 replies rendered in the UI. |
| HTTP 500 error echo | VERIFIED, WITH DEVIATION | Run o: two identical canary + `PRIVSCN-ERR` sends (two sends rather than one); both HTTP 500 replies rendered. |
| Chunked response | REQUEST VERIFIED; UI COMPLETION UNVERIFIED | Run o logged HTTP 200 and `SSE_BODY_SENT`; UI completion was not unambiguously observed. |
| Slow response | VERIFIED | Run p sent the canary + `PRIVSCN-SLOW` once; `PRIVACY_CANARY_ASSISTANT_003` rendered after the 1-second-frame wait. |
| Oversized response / byte limit | UNVERIFIED | No byte-limit field was reachable in the attempted chat frames; no oversized request was sent. |
| Normal response and file/image cards | VERIFIED | Runs l/o rendered the normal 200 response and file/image cards. This does not establish an asset GET. |

- **Run-o deviation:** the 500 case was sent twice identically instead of once; both replies were rendered. Its chunked case is supported at request level only (200 + `SSE_BODY_SENT`), not by an unambiguous UI completion observation.
- **Run-p fact:** the slow-case assistant response rendered after the documented 1-second-frame wait. Save remained unconfirmed; the keyboard attempts did not establish the required save-panel/cancel/destination observations.
- **Mock log (`mock-request-log-run2.txt`):** GET `/__health` 200 ×1; POST `/v1/chat/completions` 200 ×3 and 500 ×2; `SSE_BODY_SENT` ×3, each 777 bytes, with identical SHA-256 `22025129b7e622a1abd036d056e25bf4dece7183815ad0b39401cffd44ed63b2`. No GET `/v1/models` or `/assets` was logged.
- **Manifest comparison:** `pre-first-launch-manifest.json` and `post-exit-manifest-run2.json` each contain five entries; all five match on `path`, `size`, `mtime`, and `mode`, with no additions, removals, or differing entries:

| Relative manifest entry | Result (`path`, `size`, `mtime`, `mode`) |
|---|---|
| `.` | EQUAL |
| `Library` | EQUAL |
| `Library/Application Support` | EQUAL |
| `Library/Application Support/ForgetfulChat` | EQUAL |
| `Library/Application Support/ForgetfulChat/config.json` | EQUAL |

- **Config:** `config.json` SHA-256 is `adf3f968217e45822ce8a77eff48bdd1340fb225f655f6dbc787861656adefee`; it matches the seeded baseline.
- **Canary search:** seven forms (raw, UTF-8, UTF-16LE, UTF-16BE, Base64-UTF-8, Base64-UTF-16LE, Base64-UTF-16BE) had **0 hits each** across 25 regular files / 2,109,295,105 bytes; no unreadable files. This scan covered the operator scratch case root `fc-priv02c-20261111` and its temporary-home Application Support artifacts; the case-root path is in the handoff.
- **Trace:** retained `fs_usage-raw.txt` in the operator scratch case root `fc-priv02c-20261111` (path in handoff), 2,109,290,536 bytes. It contains 8,444,184 raw lines and 455,583 lines matching `creat|write|unlink|rename|open` case-insensitively; these are system-wide raw counts, not app-attributed counts. A bounded format sample of lines 1–50, 4,688,589–4,688,638 (centered on line 4,688,613), and the last 50 lines showed the process-name `.threadid` suffix and no separate PID field/label in each span. This agrees with the local `fs_usage` man-page check recorded in run r. PID filtering is unavailable; do not filter on `.threadid`, do not claim no writes, and do not fabricate a filtered trace.
- **Exit state:** all tracked app/mock/trace PIDs `25744, 25749, 25750, 25753, 29629, 29633, 29634, 29767` were absent; TCP `127.0.0.1:8899` was closed. The case root and expected artifacts were present at recheck.
- **Limitations:** file-URL Save cancellation, oversized byte-limit handling, discovery, signed-image/asset GET, and HTTP 401 remain unverified or absent as stated above. Chunked UI completion is not unambiguous. Wide-mode `fs_usage` for the n/o/p raw has no PID column, so app-level trace attribution and any no-write conclusion are unavailable. The PRIV-02 result remains Partial, not a privacy pass.

### Slice-4 documentation gate — PRIV-02 final (runs o+p)

- Command: `python3 scripts/check_docs.py`
- Exit: 0 (passed) — check ID `20261111-103100-python3-5b584117`.
- Result/artifacts: `PASS: 18 requirements, weight 69, 78 acceptance cases, four full-label diagram pairs, local documentation links and measured usage views.` Log: `docs/development/checks/20261111-103100-python3-5b584117.log`; record: `docs/development/checks/20261111-103100-python3-5b584117.json`. Documentation consistency only; this does not imply app behavior or privacy verification.
