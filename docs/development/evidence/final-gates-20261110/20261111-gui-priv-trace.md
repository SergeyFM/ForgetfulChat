# GUI/privacy trace manifest — slice 1 of 2

Status: **PARTIAL**. UI slice, REL-03 (slice 3), and partial PRIV-01 and PRIV-02 runs (slice 4) are recorded; PRIV-03–PRIV-06 remain pending. Do not treat absent rows as zero findings.

Candidate: `0.1.0-dev.20261110`\
Executable SHA-256: `67c3a0edb106b8ec17d9c3f4172e22ecad7eaba67cb1c8df6ac66357995ac022`\
ZIP SHA-256: `d84cb9cd24b3cd500a91ec96e5a357f45b76ae74358e8d6464fbfe4f943f7cd3`\
Host: macOS 26.7.1 (25G241), arm64, Swift 6.4. All personal paths are represented by `<temporary-home>`; no credential values are recorded.

## Per-case trace

| Case | Canary | Touched paths/artifacts (sanitized) | Before/during/after tree & metadata | Post-exit canary search |
|---|---|---|---|---|
| UI-01 | `FC_UI01_CANARY_20261111_9C41` | `<temporary-home>/Library/Application Support/ForgetfulChat`; temporary `before.json`, `after.json`, `launch.out` | Before snapshot: target app-support directory present, directory mode 0700, size 64. During snapshot: **not captured**. After snapshot: target directory remained mode 0700, size 64, no child entries. Launch output file size 0 bytes. Metadata snapshots exist; exhaustive equivalent before/during/after comparison is **incomplete** because there is no during snapshot. | Searched 3 temporary-home files for 7 forms: raw, UTF-8, UTF-16LE, UTF-16BE, Base64(UTF-8), Base64(UTF-16LE), Base64(UTF-16BE). **0 hits**. LaunchServices combined stdout/stderr artifact was empty; app-internal stdout/stderr was not captured separately. |
| UI-02 | not generated — no session content submitted | attempt 1: unverified LaunchServices home, no valid trace artifacts; attempt 2: `<temporary-home>/Library/Application Support/ForgetfulChat/config.json`, `before.json`, `during.json`, `after.json`, `launch.out`, `launch.err`, `open.exit`, `app.pid`, `mock.stdout`, `mock.stderr` | Attempt 2: one config entry before/during/after, snapshots equal, config hash unchanged (`adf3f968217e45822ce8a77eff48bdd1340fb225f655f6dbc787861656adefee`). Attempt 1 has no valid snapshots. | Not run: no canary was generated or entered. Attempt 2 LaunchServices stdout/stderr 0 bytes each; mock stdout 11 bytes, stderr 0 bytes; no mock log created. |
| UI-03 | pending — no attempt | none | not run | not run |
| UI-04 | pending — no attempt | none | not run | not run |
| UI-05 | pending — no attempt | none | not run | not run |
| UI-06 | pending — no attempt | none | not run | not run |
| UI-07 | pending — no attempt | none | not run | not run |
| UI-08 | pending — no attempt | none | not run | not run |
| UI-09 | pending — no attempt | none | not run | not run |

## Trace boundaries and follow-up

- UI-01 used no seeded settings because UI-01 explicitly tests no-config startup. UI-02 attempt 2 seeded only the synthetic fixture, but no acceptance interaction or session content was created.
- UI-02 attempt 1 was aborted after discovering that its LaunchServices HOME variables were not verified and the mock did not start; do not interpret that run as a temporary-home privacy trace.
- A tool-generated accessibility response included a local profile path in its `elements_file` metadata. Kind: personal local filesystem path; value redacted, and the path is not reproduced or treated as a project artifact.
- UI-01 canary was typed into the composer, read back via accessibility, then the draft was discarded using the observed quit confirmation. No session content was explicitly saved.
- Preflight was read from the existing handoff; it was not repeated. Preflight hash/signature/host facts are recorded in the companion report.
- Slice 2 must append PRIV-01–PRIV-06 and REL-03 data without replacing these UI rows, repeat the privacy comparison/search protocol for its own isolated cases, and change this status only when the combined trace is complete.

## Documentation gate

- Command: `python3 scripts/check_docs.py`
- Exit: 0 (passed) — check ID `20261111-021540-python3-7e676a0e`.
- Evidence log: `docs/development/checks/20261111-021540-python3-7e676a0e.log`; record: `docs/development/checks/20261111-021540-python3-7e676a0e.json`.
- Scope note: documentation consistency only; this result does not imply app behavior or privacy verification.

## Slice 3 append — verified REL-03 and privacy trace status

| Case | Canary | Touched paths/artifacts (sanitized) | Before/during/after tree & metadata | Post-exit canary search |
|---|---|---|---|---|
| REL-03 | Not applicable — release launch smoke, not a privacy-content scenario | Candidate release ZIP and fresh extracted app (temporary extraction path withheld); verified run handoff: `docs/development/handoffs/gui-priv-privrel-20261111d.json` | ZIP SHA-256 `d84cb9cd24b3cd500a91ec96e5a357f45b76ae74358e8d6464fbfe4f943f7cd3` matched before extraction and after smoke. Privacy filesystem manifests and `fs_usage` were not part of this release-smoke evidence. | Not applicable; no privacy canary scan was performed or inferred. |
| PRIV-01 | Not generated — case not run in this checkpoint | No case paths or artifacts collected | No case snapshots or trace captured | Not run |
| PRIV-02 | Not generated — case not run in this checkpoint | No case paths or artifacts collected | No case snapshots or trace captured | Not run |
| PRIV-03 | Not generated — case not run in this checkpoint | No case paths or artifacts collected | No case snapshots or trace captured | Not run |

REL-03 runtime evidence: seven one-second timestamped live samples from 2026-11-11 02:33:24 through 02:33:30 +03:00, each with one matching PID; Cmd-Q was followed by verified process absence; post-quit `codesign --verify --deep --strict` exited 0. Tested host: macOS 26.7.1 (25G241), arm64, Swift 6.4. This is not a privacy trace. PRIV-01..03 remain unverified; no session canary, touched-path manifest, or pre-launch filesystem trace exists for these cases in this checkpoint.

## Slice 3 documentation gate

- Command: `python3 scripts/check_docs.py`
- Exit: 0 (passed) — check ID `20261111-025333-python3-ecf02413`.
- Evidence: `docs/development/checks/20261111-025333-python3-ecf02413.log`; record: `docs/development/checks/20261111-025333-python3-ecf02413.json`.
- Scope: documentation consistency only; this does not imply app behavior or privacy verification.

## Slice 4 append — PRIV-01 partial run

| Case | Canary | Touched paths/artifacts (sanitized) | Before/during/after tree & metadata | Post-exit canary search |
|---|---|---|---|---|
| PRIV-01 | `FC_PRIV01B_CANARY_20261111_659E` | (temporary-home)/Library/Application Support/ForgetfulChat (seeded config.json only); deterministic local mock 127.0.0.1:8899; case-root artifacts incl. filtered-trace.txt; raw fs_usage stream (deleted after filtering, total line count unavailable) | Pre-first-launch manifest **not captured** (limitation). Baseline and post-exit manifests (top-level JSON lists, 2 entries) equal; seeded config SHA-256 `adf3f968217e45822ce8a77eff48bdd1340fb225f655f6dbc787861656adefee` unchanged across restart. fs_usage window started before first launch: 2 known-app-PID lines, 0 write-keyword matches. | 7 forms (raw/UTF-8/UTF-16LE/UTF-16BE/Base64 of each) over captured case files and Application Support, excluding synthetic source input and source fixture: **0 hits**. |

Notes: scenario partially executed (Chat 1 sent, mock Thought disclosure rendered; Chat 2 unsent draft). Unverified: native-vs-tag thoughts, pending attachment, explicit image-generation action, detected file card. Restart opened to empty Welcome (session content not restored). Handoffs: gui-priv-p01-20261111f.json (launch-only) and gui-priv-p01b-20261111g.json (executed run + cleanup).

## Slice 4 append — PRIV-02 partial run

| Case | Canary | Touched paths/artifacts (sanitized) | Before/during/after tree & metadata | Post-exit canary search |
|---|---|---|---|---|
| PRIV-02 | `FC_PRIV02_CANARY_20261111_AD77` | (temporary-home)/Library/Application Support/ForgetfulChat (seeded config.json only); deterministic local mock 127.0.0.1:8899; isolated case-root artifacts (raw fs_usage stream lost before filtering; surviving partial filter contains unrelated processes — non-conclusive; no filtered-trace.txt produced) | Pre-first-launch manifest (top-level JSON list, 2 entries) captured before the initial launch; post-exit manifest (recovery run, 2 entries) compared equal; seeded config SHA-256 `adf3f968217e45822ce8a77eff48bdd1340fb225f655f6dbc787861656adefee` unchanged. Raw trace lost before PID filtering: write-keyword observation **unverified** — no no-write conclusion. | 7 forms (raw/UTF-8/UTF-16LE/UTF-16BE/Base64 of each) over 8 captured case files and Application Support, excluding synthetic source input and source fixture: **0 hits**. |

Notes: reached Provider settings and Image settings (keyboard only); 0 of 5 sub-paths verified (discovery, signed image URL, Save canceled, 401/500 error echo, oversized/chunked download). Handoffs: gui-priv-p02-20261111i.json (executed run + cleanup) and gui-priv-p02rec-20261111j.json (recovery + post-exit verification).

## Slice 4 append — PRIV-02 retry (run l)

| Case | Canary | Touched paths/artifacts (sanitized) | Before/during/after tree & metadata | Post-exit canary search |
|---|---|---|---|---|
| PRIV-02 | `FC_PRIV02R_CANARY_20261111_3B2C` | (temporary-home)/Library/Application Support/ForgetfulChat (seeded config.json only); deterministic local mock 127.0.0.1:8899; case-root artifacts including `fs_usage-filtered.txt` and `fs_usage-counts.txt` (raw trace deleted after durable filter/counts) | Pre-first-launch and post-exit manifests compare equal (5 entries); config SHA-256 unchanged. Raw trace: 2,598,590 lines; PID-filtered 0; write-keyword 0; `pids.txt` listed only app PID 24195, no descendants; no no-write conclusion is drawn. | Seven forms (raw, UTF-8, UTF-16LE, UTF-16BE, Base64-UTF8, Base64-UTF-16LE, Base64-UTF-16BE): 0 occurrences for each across 10 regular case-root/Application Support files; no separate typed-source file existed; source fixture excluded. |

Notes: mock log — GET `/__health` 200 ×1; POST `/v1/chat/completions` 200 ×1 and 429 ×4; `SSE_BODY_SENT` ×1; no other groups. GUI showed a canary response with file/image cards; Save was unconfirmed and error/stream rendering unattributed. Discovery, signed-image fetch, file Save cancellation, 500, chunked/slow, and oversized paths remain unverified or partial; see the run-l section in `20261111-gui-priv-report.md` for per-sub-path evidence. Teardown recheck found app, mock, and trace PIDs absent and port 8899 closed.

## Slice 4 continuation — PRIV-02 runs o+p

| Case | Canary | Touched paths/artifacts (sanitized) | Before/during/after tree & metadata | Post-exit canary search |
|---|---|---|---|---|
| PRIV-02 run o | `FC_PRIV02C_CANARY_20261111_9D4E` | Seeded `Library/Application Support/ForgetfulChat/config.json`; deterministic local mock; operator scratch case root `fc-priv02c-20261111` with `mock-request-log-run2.txt` and retained wide-mode `fs_usage-raw.txt` (PID attribution unavailable). | Combined pre-first-launch/post-exit run2 manifest: all 5 entries equal on path/size/mtime/mode; config SHA-256 matches seeded baseline. | Seven forms: 0 hits each across 25 regular files / 2,109,295,105 bytes; no unreadable files. |
| PRIV-02 run p | `FC_PRIV02C_CANARY_20261111_9D4E` | Same sanitized temporary-home settings scope and case-root artifacts; slow-response run recorded in `gui-priv-p02p-20261111p.json`; raw trace retained, not PID-filtered. | Same combined post-exit comparison: no differences among the 5 manifest entries; config SHA-256 matches seeded baseline. All tracked PIDs absent and port 8899 closed at recheck. | Same combined seven-form scan: 0 hits each across 25 regular files / 2,109,295,105 bytes; no unreadable files. |

Notes: run o rendered both HTTP 500 error replies after two identical sends (deviation: two sends, not one); its chunked case has request-level 200 + `SSE_BODY_SENT`, but UI completion is not unambiguous. Run p sent the slow case once; `PRIVACY_CANARY_ASSISTANT_003` rendered after the 1-second-frame wait. The raw trace is 8,444,184 lines / 455,583 write-keyword matches, system-wide. First 50, middle 50 around line 4,688,613, and last 50 sampled lines show process-name `.threadid` suffixes and no PID column; do not filter by thread ID or draw a no-write conclusion. See `20261111-gui-priv-report.md` for the final per-sub-path statuses and limitations.
