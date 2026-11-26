# Privacy verification protocol — R-12

This is a required implementation/release plan, **not a test result**. Scope and
limits are normative in [SPEC §9](../SPEC.md#9-privacy-and-persistence-contract).
The application exists; this protocol remains a release gate until its checks
have actual recorded evidence. Tests use synthetic data, never personal prompts or
provider secrets. Test artifacts themselves may persist synthetic canaries in
a dedicated development evidence directory; this is not a shipped app feature.

## Preventive controls to verify

- `EphemeralStreamTransport` and `EphemeralAssetTransfer` in
  `Sources/ForgetfulChat/Net/EphemeralTransport.swift` construct ephemeral
  sessions for chat, discovery, image generation and returned assets, with no
  cache, cookies or credentials store, background session, file downloads or
  global shared sessions.
- Incremental responses, image decoding, thumbnails, attachments and candidate
  regeneration buffers are RAM-only. ImageIO caching is disabled. No WebView,
  document autosave, recent documents, window restoration, chat UserDefaults,
  bookmarks, telemetry, or content-bearing console/unified-log calls.
- Only ConfigRepository receives a settings-only schema, no chat-store reference.
  SaveCoordinator requires a request tied to an explicit Save click and approved
  destination, validates names, handles atomic replacement without orphan files,
  and adds nothing to recent documents. No implicit image/file saves.
- Clipboard Copy is explicit and marked transient/concealed where available;
  quit clears only the matching owned pasteboard changeCount by default.
- Microphone capture begins only after an explicit Dictate/Voice Mode action and
  granted macOS permission; denial admits no capture or provider request. No OS
  dictation service is invoked. Voice Mode may capture while chat generation is
  in progress, but pauses the microphone during each speaker playback to prevent
  feedback. “Speak thoughts” is session-only; disabling it clears queued thought
  speech without changing the transcript or saved settings.
- Capture, upload, TTS response and playback buffers are RAM-only, bounded to the
  limits in SPEC §3.7. Sentence/paragraph speech chunks and their queue are also
  bounded RAM data; the 64 KiB speech queue suspends its producer at capacity
  until playback frees space. Include each operation's peak in the shared
  session-budget reservation and release on completion/cancellation/chat switch/deletion/quit.
  No audio staging file, audio cache, raw-body log or persisted audio history.
- Termination cancels tasks, invalidates callbacks and releases all stores and
  audio reservations; no transcript cleanup routine is needed because no
  transcript was written.

A code search for write APIs supports this review but cannot prove no disk I/O.
Review dependencies and Foundation/AppKit side effects as well as app code.

## Harness and evidence

The operator-assisted harness exists at `scripts/privacy-check.sh`. It launches
the actual app bundle against a deterministic loopback mock for scenarios
`priv01` through `priv06`; it does not contact a live provider. It has no
scripted UI driver: the operator performs the UI actions in the active console
session. `--selftest` checks only harness plumbing and is not an application
privacy result. `scripts/gui-smoke.py` separately exercises a synthetic chat and
image path, but that smoke is also not a full privacy result.

The harness must be run with the existing active macOS console account and a
synthetic fixture. It seeds `scripts/fixtures/privacy-check-settings.json` into
the private test home with only the loopback mock endpoint, using a 0700
Application Support directory and a 0600 settings file. The filesystem baseline
is taken after this explicit settings exception is present; the fixture contains
no conversation canaries. PRIV-03 and PRIV-04 explicitly exercise settings Save,
so their only permitted additional settings change is the app's `config.json`
with mode 0600 under the verified 0700 support directory. Other scenarios
should save no additional settings.
Because this scenario begins with a synthetic settings file, it does not test
the separate first-launch assertion that an absent config remains absent.
For release acceptance, pass `--app-bundle <candidate>/ForgetfulChat.app`; the
harness then verifies and launches that exact signed bundle with the temporary
home. Runs without this option wrap the current release executable in a small
ad-hoc test bundle and are development checks, not packaged-bundle evidence.
It records a file-activity trace when the required tracing
privileges are available; absent/unattributed trace evidence is incomplete, not
pass. The process-name-filtered command uses
`fs_usage -w -f filesys <app-process-name>`; an invalid mode or an exited trace
process must fail the run. The harness starts capture before each LaunchServices open and
refuses to launch while another live process with the app executable name is
present. This includes startup I/O while keeping raw trace data scoped to the
target process name. The sanitizer normalizes canonical
`/private/var/folders` aliases so runtime temporary roots do not remain in
shared trace evidence. No remote debug server or test command is exposed in the
release app. A focused transport unit test or harness selftest cannot replace
launching and exercising the actual app.

On 2026-11-20, UAT 0.1.0-uat.20261120.4 completed a partial packaged-app
PRIV-01 UI smoke on macOS 26.7.1 (25G241), arm64: two mock chats, image
generation, a pending draft, normal quit and empty reopen; 4,691 process-name
trace rows captured from before LaunchServices open; empty monitored
support/scratch diffs; unchanged clipboard; and no app-tree canary hits. The
trace contained seven RW opens to `/dev/dtracehelper` and the sanitized TMPDIR
root, with no content write calls. The synthetic attachment fixture was not
attached and tagged-thought display was not verified in this run. PRIV-01 and
full R-12 acceptance (including force quit and explicit save/cancel cases)
remain open. The current candidate evidence is linked from [the requirements
register](../requirements-and-tests.md); no UAT build should be described as
passing R-12 until case-specific trace evidence exists.

### 2026-11-20 packaged PRIV-01 follow-up

The exact packaged UAT 0.1.0-uat.20261120.4 completed another partial
operator-driven run on macOS 26.7.1 (25G241), arm64. Two synthetic chats,
native-thought disclosures, code/file/image URL cards, mock image generation,
normal quit with an unsent draft, and empty-session reopen were observed. A
synthetic attachment drag did not produce an attachment chip and was not
submitted; tagged-thought display was not confirmed. The process-name trace
captured 4,078 rows from before each LaunchServices open; seven RW opens were
limited to `/dev/dtracehelper` and TMPDIR, with no write/create/rename/unlink
calls observed. Support/scratch diffs were empty, clipboard unchanged, and
canaries had no app-tree hits. This does not close PRIV-01 or R-12. See the
[operator note and artifacts](../development/evidence/privacy/20261120-132638-priv01/operator-note.md).

### 2026-11-20 packaged PRIV-01 UAT .5 follow-up

The exact packaged UAT 0.1.0-uat.20261120.5 completed a rerun on macOS 26.7.1
(25G241), arm64, Apple Swift 6.4. Two separate synthetic chats showed native
thought disclosures, code blocks, and file/image URL cards. Image generation
from selected chat-one text containing `PRIVSCN-IMG` succeeded. The operator
left a synthetic draft unsent, confirmed normal quit, then observed an empty
welcome screen after the harness reopened the app and quit the verification
instance. Exit was 0; the trace captured 3,982 process-attributed rows across
both launches, with seven RW opens limited to `/dev/dtracehelper` and the
sanitized temporary root and no write-like operations. Support/scratch app
deltas were empty, the clipboard was unchanged, and the canary scan was clean
with the fixture allowlisted. Attachment submission and tagged-thought display
remain unverified, so this is partial PRIV-01 evidence and does not close R-12.
See the [operator note and artifacts](../development/evidence/privacy/20261120-143833-priv01/operator-note.md).

### 2026-11-20 packaged PRIV-02 UAT .5 follow-up

The exact packaged UAT 0.1.0-uat.20261120.5 completed a partial
operator-driven PRIV-02 run on macOS 26.7.1 (25G241), arm64, Apple Swift 6.4.
Loopback model discovery succeeded; synthetic file/image URL cards appeared
and both Save panels were canceled; isolated 429 and 500 responses, chunked
output and a roughly four-second slow stream were exercised. The harness exited
0 with 2,911 process-attributed trace rows, empty monitored support/scratch
application deltas, unchanged clipboard, and a clean app-tree canary scan with
the explicitly submitted synthetic attachment allowlisted in scratch. The
harness self-test's 401 check is fixture plumbing only. The app-facing 401,
error-echo and oversized-asset cases, and a confirmed successful asset Save,
were not exercised. This is partial PRIV-02 evidence and does not close PRIV-02
or R-12. See the [operator note and artifacts](../development/evidence/privacy/20261120-150257-priv02/operator-note.md).

### 2026-11-21 packaged PRIV-02 follow-up

The exact packaged UAT 0.1.0-uat.20261120.5 was exercised on macOS 26.7.1
(25G241), arm64, Apple Swift 6.4. The operator used the synthetic loopback for
discovery and the 429/401/500 paths, completed chunked and slow streams, and
clicked Save for both 33 MiB content-length and chunked asset cards. The app
rejected both over its 32 MiB limit. The harness exited 0 with 2,630 attributed
filesystem rows; support/scratch application deltas were empty, clipboard was
unchanged, and app-tree canaries were clean with the explicit attachment
allowlisted in scratch. A focused rerun exercised the HTTP error-echo path;
the accessibility capture redacted its synthetic token, and the mock log
intentionally excluded response bodies. Successful asset Save remains
untested. See the [operator notes and artifacts](../development/evidence/privacy/20261121-142510-priv02/operator-note.md)
and [focused echo run](../development/evidence/privacy/20261121-142711-priv02/operator-note.md).

### 2026-11-20 packaged PRIV-03 follow-up

The exact packaged UAT 0.1.0-uat.20261120.5 completed explicit synthetic
settings Save, generated-image Save and downloaded-file Save, including a
replacement attempt whose overwrite confirmation was canceled. Exit was 0;
3,051 process-attributed rows showed only the settings and approved output
changes. The settings file and saved outputs were mode 0600, and clipboard was
unchanged. Failed-target Save behavior remains untested. See the
[operator note and artifacts](../development/evidence/privacy/20261120-150936-priv03/operator-note.md).

### 2026-11-21 packaged PRIV-04 through PRIV-06 follow-ups

The exact packaged UAT 0.1.0-uat.20261120.5 completed partial operator-driven
checks on macOS 26.7.1 (25G241), arm64, Apple Swift 6.4. PRIV-04 canceled a
quit prompt while two streams were active, then saved the confirmation-disabled
preference and completed a normal quit; its 4,482-row trace and narrow settings
write are recorded in the [operator note](../development/evidence/privacy/20261121-140801-priv04/operator-note.md).
PRIV-05 force-quit during a stream, reopened to an empty welcome screen and
observed no support/scratch delta across 4,571 trace rows; decode and settings
temporary-write interruption remain untested. See the [operator note](../development/evidence/privacy/20261121-141446-priv05/operator-note.md).
Two PRIV-06 runs verified that a newer external clipboard sentinel survives
quit and that an unchanged app-owned copied response is cleared on quit. The
first run also observed a browser request only after explicit Open. Both keep
clipboard evidence to hashes and byte counts. Real credential forwarding was
not tested. See the [external-value note](../development/evidence/privacy/20261121-141658-priv06/operator-note.md)
and [app-owned-value note](../development/evidence/privacy/20261121-141818-priv06/operator-note.md).

These runs add case-specific evidence but do not close PRIV-01..06 or R-12.
Attachment submission, tagged thoughts, successful asset Save, failed Save
targets, force quit during image decode/settings temp write, credential
forwarding, and full UI/IME coverage remain open. The result applies to UAT
0.1.0-uat.20261120.5; the subsequent .21.2 package was a clean rebuild with a
different Mach-O hash, and the matching source snapshot is not an exact-binary
privacy rerun.

Run from the existing active macOS console account. Launch the test instance
with its own temporary home and use only synthetic provider settings, input and
save destinations. Keep existing app instances closed during a run. Verify the
temporary Application Support path before seeding settings. Discover the
runtime temp and other OS paths and keep the monitored app PID, child PIDs,
bundle ID and OS/build metadata in sanitized evidence. A temporary home isolates
settings. OS services, the clipboard and the GUI session are shared.

Use keyboard input that leaves the clipboard alone for PRIV-01 through PRIV-05.
For PRIV-06, obtain an exclusive desktop window and set a disposable
synthetic clipboard value with `printf %s FORGETFULCHAT_SYNTHETIC_CLIPBOARD | pbcopy`
after saving any clipboard contents you need. If the desktop or permission is unavailable, defer
that case and continue independent work. Skip experiments that specifically
require a separate login.

Capture a filesystem baseline and continuous file-activity trace from BEFORE
launch until AFTER exit, including child processes and reads/writes/rename/delete,
using available macOS tracing tools (e.g. fs_usage with necessary permissions).
If tracing privileges are unavailable, mark PRIV incomplete; a directory `find`
is only supplementary. The harness now starts its command-name filter before
LaunchServices opens the app; verify every live app process is uniquely the test
bundle and inspect recorded descendants before accepting the trace.
Include Library/Application Support, Caches, Preferences,
Saved Application State, HTTPStorages, WebKit, Containers/Group Containers,
Logs/DiagnosticReports, TMPDIR/private temp and explicit save targets. Attribute
writes to the app/PID and include all touched paths, not only known directories.

Use unique harmless canaries in title, draft, user/assistant text, thoughts,
error body, attachment name/content and image/file bytes. Compare before/during/
after trees and metadata; search raw, UTF-8/16 and known base64 forms in touched
files, captured stdout/stderr and accessible relevant OS logs after exit. Trace
captures catch writes that were later deleted. Do not collect real user logs or
claim Spotlight/lsof sampling proves absence of transient files.

For each case record command/tool version, date, app build hash, OS/toolchain,
scenario driver, exit status, sanitized trace, touched-path manifest, canary
search results and exact allowlisted exceptions. Never embed actual user
credentials or prompts in evidence. Archive evidence separately from release ZIP.

## Cases and outcomes

| ID | Scenario | Required observation |
|---|---|---|
| PRIV-01 | New launch, two mock chats, native/tag thoughts, pending draft/attachments, generated image, file cards, synthetic Dictate/Voice Mode, answer-level Speak and selected-text Read Aloud; normal quit | No app-controlled content/audio writes during runtime or after exit; denied permission admits no capture/request; absent config stays absent if not saved; reopen empty |
| PRIV-02 | Discovery, signed image URL, file URL Save canceled, 401/500/error echo, oversized/chunked download, synthetic TTS/STT transfers, queued speech chunks and secret canaries | Ephemeral policy on every path; no cache/cookie/temp/body/audio log; audio/content/transfer/queue caps cancel or terminate safely; synthetic auth and request/response bodies absent from logs/evidence; canceled save creates no destination |
| PRIV-03 | Save settings including synthetic TTS/STT profiles/defaults; save generated image and decoded file; overwrite/cancel/fail panel targets | Only 0700 support dir/0600 settings plus approved outputs; settings contain provider configuration only and no audio/history; accurate bytes/MIME; no partial files or unrelated overwrite; failure leaves existing content intact |
| PRIV-04 | Quit/close during two streams, generation-time capture, speech-chunk playback or each Voice Mode stage; Audio Stop, chat Stop, switch/delete, thought-voice toggle off, Cancel quit then Confirm | Cancel preserves unrelated state; Audio Stop cancels capture/synthesis/playback but keeps admitted chat requests, while chat Stop cancels LLM work; switch/delete/Confirm cancel audio and streams, invalidate late callbacks and release reservations; toggling thoughts off drops queued thought speech; no stale transcript or playback; exit reopens empty with no restoration snapshot |
| PRIV-05 | Force quit during audio capture/transfer/playback, streaming, decoding and settings temp write; restart | No session-content/audio artifact; settings is old or new valid config; interrupted settings-only temp handled safely on next load; OS crash artifacts separately classified, never silently deleted |
| PRIV-06 | Copy, copy elsewhere, browser handoff, external request logging | Own unchanged clipboard cleared; newer clipboard untouched; no automatic browser open; external/browser/provider retention clearly outside app guarantee; no credentials forwarded to asset host |

Audio coverage is an extension of PRIV-01, PRIV-02, PRIV-04 and PRIV-05, not a
new canonical requirement ID or evidence result. Run with synthetic utterances,
synthetic provider credentials, and mock endpoints. Exercise microphone denial
and grant explicitly; record the actual macOS permission state and operator
action. Denial must produce no capture or speech-provider request. For allowed
capture, trace from before activation through completion/quit and verify no
app-controlled audio file, temporary file, cache, request-body log or content
write. Exercise capture during generation, microphone pause during speech
playback, sentence/paragraph chunking, queued utterances and thought-queue
removal. Test the 120-second/16-MiB capture limits, 16-MiB transfer/response
limits and 64-KiB text limits at their effective boundaries. Use a mock that
reports only request counts, booleans, sizes and hashes; do not retain raw audio,
transcripts, Authorization values or response bodies in evidence. Search
captured app-controlled paths and logs for synthetic canaries without printing
matching secret values. Hold mock callbacks and verify Stop, chat switch,
deletion and quit release reservations and reject late results. While playback
is active, observe that the microphone remains inactive and no transcription
request or feedback recording occurs. Provider/proxy retention after the
explicit request remains external to this app trace.

Normal failed config saves remove their sibling temp. After force quit a stale
settings-only temp may remain: on next launch remove only app-named 0600 regular
temps inside the verified support directory, never arbitrary files/symlinks.
Record this settings exception in the touched-path manifest; it must contain no
session content. Do not promise cleanup ran during an uncatchable process kill.

## Release decision

Any unexpected app-controlled session-content write, including a deleted temp
or content-bearing log, fails R-12. Allowed settings/manual outputs must be
listed precisely. A canary found in an OS/external artifact needs attribution
and documentation; no whole-system forensic-erasure pass may be claimed.
OS swap/sleep images, external captures, backups and remote providers cannot be
exhaustively audited or erased by this app. Do not weaken the app-controlled
criterion because comprehensive OS auditing is impossible. Release notes must
state the actual tested boundary and remaining platform limitations.

## Explicit chat/text export amendment — 2026-11-14

User-requested Export Chat is an explicit save exception: one selected HTML file
contains the retained conversation and embedded images, without sidecar files or
external fetches. Selected-text Save writes only the chosen substring as UTF-8.
Both use native save panels and atomic 0600 output; cancel writes nothing. HTML
encoding is bounded to 128 MiB and reserves its materialization peak against the
shared session budget before encoding. Ordinary assets retain the 32 MiB limit.
All suggested export names use sanitized chatname_YYMMDDHHmmSS plus extension.
Share and Google Search require explicit selected-text actions; OS/share/browser
retention is external. Test their menu availability without transmitting synthetic
content externally. Clipboard-changing checks require a synthetic sentinel.


### Explicit combined requests and enlarged images (2026-11-15)

A compound user request authorizes one LLM call and one subsequent image call.
Only the completed answer becomes the image prompt; captured destination/auth
remain in RAM. Stop/error/truncation/deletion/session end discard the pending
step, and stale callbacks cannot revive it. Newer drafts are preserved.
Enlarging a generated image reuses the in-memory image in an app-owned fit-screen
window. It creates no file or external viewer request; close releases its content.
Retained/exported thought and answer text remain exact despite display-edge
newline trimming. Native GUI checks must use a temporary home and synthetic
content even when testing real local model services.


### Contextual image batches (2026-11-15)

A counted story/chat image command authorizes one prompt-preparation LLM call
and the specified bounded number of image calls. Preparation shares only eligible
text from that chat; thoughts and attachments are excluded. Prompt instructions
are visible saved settings. Images run serially with one captured prompt; no
automatic retry occurs on failure. Stop/deletion/quit invalidates queued attempts.
A metadata-only loopback relay may observe synthetic real-service checks: record
only counts, prompt hashes, seeds, model IDs and response sizes/hashes, never
credentials, raw prompts or image bytes. Shared screenshots/AX dumps contain only
synthetic test content; only explicit development evidence may persist it.


### Submission queue and explicit divider preference (2026-11-15)

Queue bodies, captured settings, attachments and plans are RAM-only and counted
against the session budget. Future queued turns never enter an earlier request.
Deleting a queued turn, chat reset/deletion and quit release its data. The user
explicitly authorizes saving the input-divider height on completed drag. Only a
settings preference is written; unrelated settings drafts are not committed and
no transcript content is stored. Different-scene preparation uses the visible
editable instruction, validates an exact-count bounded plan, and never silently
changes a malformed plan into image requests.


### Model-selected image actions (2026-11-15)

The current user request authorizes interpretation by the selected LLM using the
same eligible current-chat history as normal conversation. The visible policy
requires current explicit image intent and rejects quoted/negated/historical-only
commands. Tool selection is model behavior, not a deterministic English parser.
Only generate_images is executable; it can submit1–16 validated prompts to the
captured selected image provider. Thoughts and earlier planning output are never
used as story content. Structured envelopes/tool arguments and replay destinations
remain RAM-only and budgeted. Settings persist only the protocol choice and
editable action instructions. A single schema repair is authorized; it sends the
original context to the same provider and never repeats executed image work.

Scene-mode validation (2026-11-17) checks the declared plan and prompt list before
any image admission. Invalid lists can receive one schema repair, never a partial
image batch. This adds no persistence or external service.


### Block actions, limits and gallery (2026-11-17)

Whole-block Copy and message Delete are explicit user actions. Copy tests must
initialize a synthetic clipboard sentinel before changing it, capture only
synthetic results/hashes and restore an externally owned sentinel before Quit.
Do not read/preserve private prior clipboard data. Message deletion cancels an
associated active attempt/chain before removing its data; late callbacks cannot
recreate it. Gallery images are lightweight RAM references with only one decoded
current image; close/chat change releases the gallery and writes no viewer state.

Token controls and actually discovered capacity metadata are settings exceptions;
context trimming changes only outgoing content, retaining the transcript. Exact
repeat prompt snapshots remain RAM-only and budgeted. Only explicit Discovery
issues model-list GETs. This does not claim provider/OS forensic erasure, exact
tokenization or continuous trace acceptance. Functional real-service fixtures may
use metadata-only relay and synthetic low/high limit controls.


## 2026-11-24 settings transfer and completion tone

Explicit Settings export and CLI template/export are settings-only save exceptions:
they can include credentials and write only a chosen 0600 JSON file. Import validates
before replacing; no session data reaches the transfer API. Completion tone is
synthesized and played in RAM without capture, temp files or OS notifications.
For scoped verification use synthetic credentials/settings, disposable files and
a temporary app home. Check invalid import leaves the config hash unchanged and
that no chat canary enters exports; keep OS/provider limitations from §9 explicit.


2026-11-24 parallel-memory correction: image pixel reservations are acquired from
actual uncached metadata before decode, and released without staging bytes. Audio
uses an encoded-transfer lease before synthesis and resizes it atomically for
playback after network scratch is released. Cancellation during capture admission
checks generation before installing a recorder. Verification uses synthetic image
and audio data and a temporary app home; ordinary provider and OS limits remain.


2026-11-24 voice-list controls: explicit discovery sends only a bounded GET to
the configured endpoint/path with its configured auth. No utterance, text, image
or synthesis payload is included. Returned voice identifiers are settings-only
choices, committed on Save. No automatic discovery, previews or playback files
are added. Grouped speech keeps original RAM text boundaries and existing caps.


2026-11-24 live Speak follows only its owning RAM reply, using bounded4 KiB source
pages and existing synthesis/playback limits. It never records or persists audio
or source text. Settings navigation does not silently cancel an audio session;
Settings exposes phase and Stop, explicitly naming microphone activity if an
existing capture workflow is active. No new microphone permission/request is added
by Speak or by opening Settings. Synthetic tests use no physical capture/clipboard.


2026-11-24 chat voice choices are RAM-only per chat/provider and disappear with
chat/session deletion. They neither change saved settings nor trigger discovery,
preview, microphone capture or disk audio. Use synthetic saved voice lists and
exact request checks; assert temporary settings unchanged after native selection.


2026-11-25 Clear/Import are draft-only; no settings file changes before Save.
Explicit transcript speech holds at most one playing and one next encoded chunk
in RAM, with separate leases and no extra decoded player. Pause retains the current
player/lease; Stop joins the owned task and releases both leases. No audio staging,
new microphone request or clipboard mutation. Native verification uses a temporary
home, synthetic source/WAV/provider settings and process-attributed trace.
