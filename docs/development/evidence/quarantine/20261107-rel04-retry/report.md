# REL-04 fresh-extract quarantine recovery retry — 2026-11-07

**Outcome: named xattr-removal recovery and post-recovery lifecycle smoke passed; REL-04 remains open pending the trusted Open Anyway workflow.** This retry used a scratch copy only. The staged ZIP and repository source were not changed. No permissions were granted, Gatekeeper was not disabled, and no notarization claim is made.

## Read-only TCC re-probe

- `scripts/privacy-driver.swift` SHA-256: `641f4d900fce084f2c5eaeef51a447c036588236c4dc0a34bb40f4d6380fc3c8` before/after. The selected SDK was `/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`; compile exit 0 (existing deprecation warning only).
- Probe scratch: `~/Library/Caches/ForgetfulChat/rel04-tcc-probe-20261107-182108`, confirmed user-owned/writable and outside protected folders; removed after the probe.
- `privacy-driver preflight` PID 12179 exited 2, stdout `FORGETFULCHAT_GUI_PREFLIGHT {"status":"blocked","accessibility":false,"keyboard_event_posting":false}` and empty stderr. The read-only TCC query exited 0 and attributed the entries to `com.openai.codex`: Accessibility `authValue=0` (two matching records) and PostEvent `authValue=0` (one record), each with `authReason=4`. No TCC setting was changed. Raw record: `docs/development/checks/20261107-182108-python3-558f5f05.log`.

## Fresh extract and pre-launch removal

- Exact scratch location: `~/Library/Caches/ForgetfulChat/rel04-recovery-20261107-182743`. Ownership/writability and exclusion from Desktop/Documents/Downloads were checked.
- The copied staged ZIP SHA-256 matched `7780328c46ad8f6a618fee8c5736305856c4fb36163af3dcaf48edacb2da52e6`; `/usr/bin/ditto -x -k` exited 0 with empty stderr. Extracted executable SHA-256 matched `4a8da9b14196d922375431f6166772b1eb4eb4bf84f2376940a29e0012017df0`, mode `0755`.
- The fresh extraction initially had no `com.apple.quarantine` attribute (`xattr -p` exit 1, “No such xattr”). Before any app launch, the test marker `0081;6aef24da;ForgetfulChat-REL04;` was applied with `/usr/bin/xattr -w com.apple.quarantine <marker> <fresh bundle>` (exit 0, empty stderr). The pre-delete probe read the marker back.
- **Named change:** `/usr/bin/xattr -d com.apple.quarantine <fresh bundle>` ran on that freshly extracted bundle before any launch; exit **0**, stdout empty, stderr empty. The follow-up attribute probe returned exit 1 with “No such xattr,” confirming removal. The raw check preserves the exact arguments and outputs: `docs/development/checks/20261107-182743-python3-b5f835af.log`.

## Post-recovery launch and quit

- `/usr/bin/open -n <de-quarantined fresh bundle>` exited 0 with empty stdout/stderr. PID **12263** ran from `~/Library/Caches/ForgetfulChat/rel04-recovery-20261107-182743/extract/ForgetfulChat.app/Contents/MacOS/ForgetfulChatApp`; it was not under AppTranslocation.
- The process remained live for **5.301 seconds**. Its executable SHA-256 still matched `4a8da9b14196d922375431f6166772b1eb4eb4bf84f2376940a29e0012017df0`.
- Reused the staged smoke's normal quit method exactly: `/usr/bin/osascript -e 'tell application id "com.sergeyfm.ForgetfulChat" to quit'`. Exit 0, empty stdout/stderr; PID 12263 exited. No forced termination was needed.

## REL-04 disposition and cleanup

The prior quarantined first-launch evidence remains `docs/development/evidence/quarantine/20261107-rel04/report.md`: `open -n` exited 0, PID 86363 was under AppTranslocation, `spctl --assess` exited 3 (`rejected`), and no prompt wording or Open Anyway control was observed. The current read-only preflight again showed both TCC authorizations denied, so no GUI recovery was attempted. The successful pre-launch per-app xattr fallback plus non-translocated launch/hold/clean quit verifies this recovery path, but it does **not** establish the acceptance matrix's actual trusted Open Anyway workflow. Keep REL-04 open pending an authorized GUI observation and coordinator review; do not claim full REL-04 acceptance or release readiness.

An earlier intermediate retry in `docs/development/evidence/quarantine/20261107-rel04-retry/scratch-20261107-180726` removed its test marker before launch but its process probe found no PID; a separate quarantined control launch caused translocated processes. That attempt is not counted as the post-recovery pass. Its scratch directory was removed. The successful cache scratch directory above was also removed after the check; the sanitized raw checks are retained under `docs/development/checks/`.

## Next action

Use a permission-enabled authorized GUI session to observe and record the real trusted Open Anyway recovery workflow for a quarantined download. Keep Gatekeeper enabled. Minimum macOS 14, Intel, UI/privacy acceptance, and coordinator-owned DOC-03 export refresh are still unverified/open.
