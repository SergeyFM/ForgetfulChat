# Row controls, session memory and status — 2026-11-18

Final build0.1.0-uat.20261118.4; macOS26.7.1 (25G241), arm64.
Existing requirements R-02/R-10/R-12/R-13; cases UI-02/UI-06/UI-08, CFG-01/02,
STATE-01/02/03, API-06. Approved definitions/statuses remain unchanged.

Chat/provider list rows now have small rename/delete icons and no context menu.
Provider rename is a draft transaction and Make a Copy remains available in its
detail pane. Confirm before deleting chats and providers is saved, defaults true
for legacy settings, and controls both row/detail deletion paths. Disabled means
no warning; provider changes still require Settings Save and authorize disconnect
of affected chats. Settings changes themselves never apply before Save.

Session memory limit is configurable64–16384MiB, default256. It governs the
shared retained-payload plus active-reservation ledger and image decoding
capacity. Existing per-request/per-file caps remain. Lowering a limit preserves
live allocations, permits reductions/releases and rejects growth until usage
fits. Draft edits do not touch the runtime ledger; successful Save does.

The one-line icon/value status bar below input has native hover help: state,
elapsed seconds with six decimals, known context estimate/window, configured
output limit, actual streamed characters/sec, waiting chat queue count and macOS
physical memory footprint. Unavailable metrics are omitted. The context number
is the existing conservative encoded-byte budget estimate, not tokenizer usage;
speed is labelled ch/s, not tok/s. RAM is task_vm_info.phys_footprint for the app
process, independent of the session allowance, sampled once/second. Running
elapsed display is20Hz; six decimal formatting is not a promise of microsecond
UI refresh. Numeric observations are RAM-only, per attempt/chat, stale callbacks
are ignored, timers freeze on completion/Stop, queue waiting time is preserved,
and metadata is cleared on chat/session end. Request-estimate serialization
occurs while its existing request-build peak reservation is still held.

Final core419 tests/58 suites and gallery6/1 exit0. Release build and packager
exit0. New tests cover legacy Codable defaults and round-trips, save-only runtime
settings application, real budget growth beyond256MiB, safe reduction below used
memory, stream/completion/Stop/deletion/stale statistics, process-memory query and
queue elapsed time. Previous .3 tests418/58 also passed before the queue-time
correction; .3 is diagnostic, .4 is the final delivery.

Native CUA GUI used the active console account with a temporary settings home
and credential-free loopback synthetic SSE server. .3 PID4645 verified rename
icons, provider warning/cancel, no-warning provider/chat deletion with saved flag
off, draft values unchanged on disk, Save512MiB/confirmationfalse, Cancel of a
provider removal, live queue/state/speed/context/output/RAM and a completed timer
frozen at4.233299seconds across later interactions. .4 PID5010 reloaded the saved
fixture and verified aligned provider icons, Ready/Receiving status and actual
33/37MiB process-memory observations. Both apps quit normally. No personal
settings, clipboard actions or OS permission changes; only synthetic prompts
were sent. Screenshots were visually inspected in the tool; no separate image
artifact was saved. Sanitized observations are in gui-observations.json.

ZIP CRC and 10 manifest hashes pass; fresh-extract strict signature
passes. SHA-256 `ae44bd4b272b17460400388b657c62057a56cd154f88dc32223f18b22b9a4d20`. Ad-hoc signed UAT only. Existing SDK/linker warnings
remain. Full OS privacy traces, minimum-macOS14/Intel, quarantine/Open Anyway,
notarization and full acceptance remain open. Native observations do not close
those gates. The diagnostic server and temporary home were cleaned after smoke.
