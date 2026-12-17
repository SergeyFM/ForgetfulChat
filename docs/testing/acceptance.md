# Acceptance plan and evidence

This matrix defines observable expected outcomes; it is not a claim that every
case has run. Some cases have scoped implementation and UAT evidence, recorded in
the dated sections below and the [requirement register](../requirements-and-tests.md).
Current release target is **0.2.9**, authorized on 2026-12-17.
The [release report](../development/evidence/release-20261206/report.md) records
actual local chat/image/speech checks and screenshot capture on macOS26.7.1
(25G241), arm64. Earlier dated candidate/baseline results remain historical.
Full release acceptance
remains separate. Each case needs its own relevant build/OS/date, command or UI
steps, actual outcome and artifact before it counts as verified. A test count
alone does not establish coverage. Fixtures are synthetic unless a report
explicitly describes an authorized local-provider run.

## Focused unit and component cases

| ID | Stimulus | Observable expected outcome |
|---|---|---|
| STATE-01 | Add two chats, edit independent drafts/chips, rename, switch, delete active/inactive/last | IDs unique; drafts isolated; generated names use up to five whole words/36 characters; manual names persist; correct survivor selected; last returns Welcome |
| STATE-02 | Change model/provider; remove referenced provider; edit defaults during a request | Next new send uses new choice; captured request unchanged; disconnected chats disabled; no silent reroute |
| STATE-03 | Empty/attachment-only send, repeated Enter during request, four busy chats then fifth; selected-chat Stop | Empty blocked; attachment-only allowed; no duplicate sends; fifth retains draft; only selected operation canceled within 2 s |
| STATE-04 | Switch/delete chat during stream, callbacks after cancellation, concurrent image/text in same chat | Other chat runs independently; deleted chat is not recreated; stale chunks ignored; only one operation per chat |
| STATE-05 | Retry failed stream; Stop partial; regenerate success/failure/Stop; delete old provider | Same user turn, snapshot reused; partial excluded from context; success replaces all old parts; failure keeps old result; missing provider needs explicit choice |
| STATE-06 | Serialize multi-turn native/tag thoughts, errors, file cards, images and attachments; system override empty/set | Only eligible chat turns, original answer once, attachments once; no thought/error/image-generation replay; one or zero system messages with correct precedence |
| API-01 | Base `/v1/`, custom relative paths, duplicated suffix, userinfo/query/traversal, remote HTTP | Correct URL joining; invalid values rejected; configured HTTP/HTTPS accepted without a second opt-in; no certificate bypass |
| API-02 | none/bearer/header auth; custom Authorization casing; duplicate/CRLF/protected headers | Exact merge policy; empty required secret invalid; no duplicate case-folded headers or header injection; protected transport fields blocked |
| API-03 | Standard models envelope, bare-array opt-in, duplicates, malformed entries, legacy TTS/ASR and capability metadata | Correct list path; configured order/manual entries preserved; metadata never filters models or gates requests; no capability badge or billable probe; failed discovery preserves the old list |
| API-04 | Typed defaults/model overrides/extra JSON/omissions/UI values; reserved fields, depth/size overflow | Documented precedence and omissions; reserved payload/credential injection rejected; unknown optional provider parameters preserved |
| API-05 | first-byte/idle/total deadlines; endless keepalive; operation POST redirect; external signed asset | Correct independent deadlines; keepalive cannot defeat total limit; POST redirect rejected; asset request sends no provider headers/cookies/query in errors |
| API-06 | Four parallel operations reaching RAM/request limits; cancellation/failure/success cleanup | Shared budget reserved before decode/allocation; byte/request caps reject incrementally; all terminal paths release reservations |
| SPEECH-01 | Load legacy config without audio keys; edit/add/delete TTS and STT profiles, defaults and session selectors; Save/Cancel and invalid references | Existing settings load without startup rewrite or loss; defaults remain independent and reference matching profile kinds; an unset default resolves to the first profile of that kind; no matching profile leaves the action unavailable; selectors may override in session; only Settings Save persists; secrets redacted; invalid profile/default blocks Save |
| SPEECH-02 | TTS and STT requests with synthetic models, paths, auth/headers, voice/speed/format and language; change settings after request snapshot | TTS sends configured JSON and decodes a bounded binary response after validating its actual media format; STT sends multipart audio/model/optional language and decodes JSON text; captured endpoint/auth/options remain stable; secrets/body absent from errors and logs; provider-specific unsupported settings fail safely |
| SPEECH-03 | Dictate with microphone permission denied, then allowed with synthetic utterance; edit draft while recognition is pending; Stop, switch chat or delete owner | Permission requested only on explicit action; denial sends no audio and leaves typing usable; allowed result appends to owning composer without sending or losing newer draft; cancellation/switch/deletion discards pending result |
| SPEECH-04 | Voice Mode with multiple utterances and typed sends while one or more chat turns generate; exercise complete sentence/paragraph chunks, 64 KiB queue capacity, final remainder, silent capture preemption, FIFO, Stop Audio and chat Stop | Nonempty recognized utterances enter the selected chat FIFO in order while generation continues; speech uses captured TTS and bounded ordered chunks; a full 64 KiB speech backlog suspends its producer until playback frees space without dropping chunks; capture pauses only for playback and resumes afterward; silent preemption skips STT; Stop Audio ends audio but preserves admitted chat work, while chat Stop cancels LLM work; failed/stopped/deleted turns and stale callbacks do not speak |
| SPEECH-05 | Use one answer-level Speak action; explicitly select a text passage and invoke Read Aloud; change TTS profile while work is pending; Stop during request and playback | Each assistant answer has one accessible speaker action; selected text is spoken exactly; whole-answer speech uses the captured profile and includes thought only when the session-only toggle is on; Stop ends playback and invalidates late results |
| SPEECH-06 | Capture to 120 seconds and 16 MiB raw-audio limits; exercise 16 MiB upload/response and 64 KiB TTS/recognized-text boundaries; constrain session budget | First applicable cap wins; capture/receive stops before unbounded growth; exact boundary behavior is deterministic; over-limit request/response is canceled safely; peak reservation is obtained before allocation and fully released on every terminal path |
| SPEECH-07 | Open a new chat with Speak thoughts off; enable it during Voice Mode/whole-answer speech, then disable during queued thought chunks; inspect committed settings and transcript | Toggle is per-chat session-only and defaults off; disabling drops queued thought speech and blocks later thought emission; answer text remains speakable; transcript and persisted settings are unchanged |
| SSE-01 | Valid events split at every UTF-8/JSON/CRLF boundary | Same exact answer as unsplit source, no dropped bytes or replacement characters |
| SSE-02 | Multiline data event, comments, role-only/keepalive, empty choices usage | SSE event assembly correct; no blank assistant bubble; heartbeat resets idle only |
| SSE-03 | Choice index 0/1, finish_reason sibling, stop/length/content_filter/tool_calls | Only index 0 output; appropriate completion/truncation/filter/unsupported notices; no tool execution |
| SSE-04 | EOF with finish_reason, EOF without terminal, DONE without finish_reason | First/third complete; second interrupted failure retaining partial text |
| SSE-05 | Invalid JSON/UTF-8, oversized event/answer, provider error midstream | Bounded terminal error, no swallowed event or unlimited buffer; partial visible but excluded from future context |
| SSE-06 | Cancel at headers/thought/answer/DONE races; late chunks | Task token invalidated, local completion <=2 s; no failed notice for normal Stop, no subsequent mutation |
| THOUGHT-01 | Each default native alias, two aliases in same delta, custom nested string path | First matching field per delta only, complete streamed thought; invalid/nonstring fields safely ignored |
| THOUGHT-02 | Both default tag pairs, delimiters split at every character, repeated pairs | Same exact separated thought/answer independent of chunk boundaries |
| THOUGHT-03 | Unclosed opener, orphan closer, incomplete opener prefix at end, nested opener | Unclosed body stays thought; orphan closer/prefix literal answer; nested opener literal thought; no completion-time rerouting |
| THOUGHT-04 | Markers inside inline/fenced code with streaming fence splits | Code content stays code/answer, never extracted as thoughts |
| THOUGHT-05 | auto native-first/marker-first, both, native, markers, off | Exact source selection policy; auto strips duplicate marker channel when native wins; both may append duplicates by explicit choice |
| THOUGHT-06 | Per-model override vs provider profile; invalid/duplicate/oversized delimiters/paths | Exact model match overrides; validation failure prevents Save; no regex/code evaluation |
| THOUGHT-07 | Thought-only response, Stop/error during thought, regenerate failure/success | Display retained; no empty assistant context; old thought survives failed candidate, replaced with answer on success |
| MD-01 | ATX 1–6, paragraphs, quotes, ordered/unordered nested lists, pipe tables/alignment | Native block structure matches fixtures; lists capped at four levels; table cells/inline text exact |
| MD-02 | Backtick/tilde fences with language, long lines, literal tags, Copy | Code preserved exactly, label correct, horizontal scroll; explicit Copy only |
| MD-03 | Incomplete fences/tables/inline constructs during streaming | Incomplete text stays readable literal; completed blocks reparse without duplicate content |
| MD-04 | Raw HTML, scripts, markdown images, unsupported math, links | Literal unsupported content; no script/remote image fetch; link opens only on click |
| IMG-01 | b64_json/url results, response_format omitted, custom auth/headers, provider-default size, explicit custom size, extra-JSON size conflict | Correct configured request; only exact dimensions from the latest user message override the captured default and extra JSON; model-inferred sizes and shape words use the configured default; dimensions obey selected-profile constraints; first image decoded in RAM; actual MIME/extension retained |
| IMG-02 | Malformed base64, wrong magic/MIME, excessive pixels/bytes, chunked URL | Safe inline error with bounded reads/allocation; no temp file or oversized decode |
| IMG-03 | Natural-language image action with no size, shape words and explicit WIDTHxHEIGHT; Generate header and /imagine; empty prompt; pending attachments | No exact pair in the latest user message uses the captured profile default (or provider default when empty/zero), even when the LLM proposes a size; an explicit valid pair applies to the whole image batch without changing Settings; invalid sizes fail locally; empty prompt blocked; attachments retained and excluded; generated turn excluded from later chat context |
| IMG-04 | Stop, timeout, Retry, regenerate failure/success | Shared lifecycle semantics; no duplicate user prompt; previous image kept on failed regeneration |
| FILE-01 | Filename fence vs `swift` fence, open fence completed incrementally | File only for valid basename/extension; code unchanged; card appears on completed fence once |
| FILE-02 | base64 with/without name, data URI, whitespace, invalid padding | Exact decoded bytes/safe fallback name; invalid encoding is card error, not crash |
| FILE-03 | File URL with query/trailing punctuation, ordinary link, unsupported scheme | Suffix/punctuation rules; URL card has no size fetch; unsupported scheme ignored; no automatic network |
| FILE-04 | Duplicate incremental parses, unsafe path/control/long filename | Stable source-range identity; one companion per match; sanitized basename <=128 characters |
| FILE-05 | Download beyond cap, expired URL, cross-origin/downgrade redirect, error echo | Cancel safely with actionable card error; no credential forwarding or raw sensitive error body |
| ATT-01 | PNG/JPEG/WebP, GIF, HEIC with metadata | Vision parts match converted MIME; GIF first frame; bounded resize/pixels; metadata removed in RAM |
| ATT-02 | UTF-8/BOM, multibyte character at 512 KiB boundary, embedded backticks | Valid UTF-8 truncation and note; wrapping fence cannot be broken by source text |
| ATT-03 | Invalid UTF-8 known-text file, small binary, oversized binary | Invalid text explained; <=1 MiB exact base64; larger binary name/size note with no full read |
| ATT-04 | Directory/package/symlink/unreadable/changing file | Per-file rejection, no crash, no bookmark or retained private path |
| ATT-05 | Count 10/11, image >20 MiB, aggregate >40 MiB, encoded body >10 MiB | Exact boundaries; excess rejected before send; accepted chips/draft preserved |
| ATT-06 | Remove chip/delete chat/quit while reading | Canceled read/access released; no late chip resurrection or disk staging |
| CFG-01 | Codable round-trip, legacy image sizes key, missing config, schema newer than 1, malformed/oversized JSON | Round-trip settings only; legacy image profiles receive documented resolution defaults; missing defaults/no write; unsupported/corrupt disabled networking and recovery UI |
| CFG-02 | Edit settings and appearance preview; Cancel/Save; invalid field; failed write | Cancel restores committed config/theme; valid Save atomic; invalid Save disabled; failure keeps old config and draft |
| CFG-03 | File/dir symlinks, permissions, interrupted temp write, next launch | Symlinks rejected; dir 0700/file and temps 0600; stale app-owned settings temps safely removed; no personal data backup |
| CFG-04 | Unknown fonts, missing selected model, provider removed during request | Font fallback; disconnected selection visible; in-flight snapshot stable; retry requires valid explicit provider choice |
| ERR-01 | 400/401/403/429/500, JSON/HTML errors containing credentials and sent text | Bounded sanitized <=1024-character notice; no raw body/headers/query; corrective vs retry actions as specified |
| ERR-02 | Offline/DNS/TLS/deadline/stream interruption | Stable safe error; no crash/content log; partial retained; no automatic POST replay |
| ERR-03 | 429 Retry-After; repeated Retry click; image retry | Suggested wait only; one attempt at a time; user prompted about possible new billable request |
| ERR-04 | Save/config/local validation failure | Error remains at relevant control; chat unaffected; old settings/file preserved |
| SAVE-01 | Save inline file and image, cancel panel, overwrite existing output | Exact bytes and actual extension; only chosen output; cancel writes nothing; overwrite confirmed/atomic |
| SAVE-02 | Permission denied/out of space/cancel during save | Existing target intact; no orphan partial temp; Retry explicit; no recent document registration |
| SAVE-03 | URL card Save and Open | Fetch only on Save click, bounded RAM before panel; Open only on click with external-retention disclosure |

## UI, privacy and final release cases

| ID | Procedure | Expected outcome / evidence |
|---|---|---|
| UI-01 | Launch mock/test build and release bundle with no config; resize to minimum; New Chat then quit | Welcome promise accurate, setup action, no blue focus effect on sidebar New Chat at startup while keyboard operation remains available, empty prompt in flexible transcript without an empty-state scroll indicator, composer at pane bottom, reduced top gap; no endpoint Send disabled; one main window; process exits |
| UI-02 | Sidebar add/select/rename/delete via keyboard and mouse; blank rename; background stream active | Selection/drafts stable; Rename/Delete stay available after changed, same-name and rejected blank commits; blank commit retains the old title and exits edit mode; selecting a title opens its chat; delete confirmation; focus usable |
| UI-03 | Native/tag thoughts stream and complete; change Hide thoughts by default; disclosure manual override | Grey separate area stays visible by default; optional hidden default persists; manual choice takes precedence; partial thought stays accessible |
| UI-04 | Markdown fixture view, table/code horizontal scroll, links/Copy via keyboard and VoiceOver | Legible block rendering; exact Copy; no automatic external requests; accessible labels/focus |
| UI-05 | Drop anywhere in main window; mixed accepted/rejected files; remove chips | Highlight/chips/transformation notes; per-file errors; removals honored; source paths not shown/stored |
| UI-06 | Provider/image advanced tabs, image default as WIDTHxHEIGHT or Provider default, dimension increment and maximum-resolution fields, empty/zero/invalid values, no Available image resolutions field, masking/reveal, redacted preview, discovery, explicit billable test | Shared auth/headers available; default blank/zero selects Provider default; malformed max/default dimensions block Save; missing/invalid increment normalizes to 1; no resolution allowlist UI; no real history in preview; no unsolicited test/discovery; validation adjacent |
| UI-07 | Light/dark/system changes, missing fonts, largest sizes, Save/Cancel | Correct live preview/rollback; readable minimum layout/contrast; no restart |
| UI-08 | IME marked text, Enter/Shift+Enter, Esc, Cmd+N, Cmd+, narrow composer width, separator cursor/drag and focus traversal | IME commits without sending; shortcuts scoped correctly; empty-send disabled; status shares the Send/Stop row and scrolls within narrow widths; the neutral separator uses the native vertical-resize cursor and drag changes input height; completed tok/s help identifies the average as belonging to the current response; VoiceOver actions present |
| UI-09 | Cmd+W/window close/Cmd+Q while Settings open, draft only, busy/idle chats; don't ask again | Same coordinator, Cancel preserves state, Confirm terminates all; preference persists only on explicit save/confirmation |
| UI-10 | Open Providers; add/edit/select TTS and STT profiles and separate defaults; Dictate, Voice Mode, answer Speak, selected-text Read Aloud and “Speak thoughts”; deny microphone permission; VoiceOver and keyboard navigation | Independent provider kinds/defaults and per-action selections are clear; profile fields and validation are usable; microphone is requested only after activation; denial is explained without blocking typing; audio actions use compact icons with accessible labels/help; one Speak action appears per answer; per-chat thought toggle is discoverable and session-only; Voice Mode Stop stays visible and accessible; older settings remain intact |
| UI-11 | Slow streamed and queued Markdown responses; scroll upward during streaming, allow delayed Markdown/layout changes, press Jump to Latest, scroll down to the exact end, continue streaming | Manual upward scroll remains fixed through token and asynchronous row-height updates; no overlapping auto-follow animations or jumps; Jump to Latest reaches the final row and resumes following; proximity/overscroll alone never re-arms; a deliberate downward scroll re-arms only at measured bottom and stays stable there |
| REL-01 | Full swift test and release build; assembled app signature; LaunchServices launch >=5 s and close | Actual transcripts/build hashes; app stays alive, exits cleanly, no attributable crash; not just executable startup |
| REL-02 | Clean allowlist staging, ZIP list/permissions, payload digests and archive digest | No secrets/private fixtures/VCS/system metadata; five approved entries, no hidden files or symlinks, executable modes and payload hashes match |
| REL-03 | Fresh extract, signature recheck and smoke/quit; repeat on minimum/current supported macOS | Extracted app behaves correctly; tested OS and architecture explicitly listed; untested Intel not claimed |
| REL-04 | Download quarantined artifact, first launch and trusted Open Anyway workflow | Actual macOS prompt/recovery documented; no global Gatekeeper disable; notarization not claimed |
| DOC-01 | Run python3 scripts/check_docs.py | Requirement totals/status/acceptance links and all diagram label/source pairs consistent |
| DOC-02 | Read README, notices, license, release notes vs actual filesystem | No placeholder claims or nonexistent command presented as current; SergeyFM MIT and actual assistance credited |
| DOC-03 | Compare the public README usage table with the measured accounting checkpoint; check non-overlapping sources and arithmetic | Public table states its cutoff and partial coverage; source rows sum to the subtotal; cached/reasoning are included subsets; detailed exports stay local and are not required for a clean-source check |
| DOC-04 | Public artifact/ZIP scan for secrets/personal paths, fixture policy and explicit allowlist | No literal credentials/personal endpoint/home paths; local data excluded; findings reported without printing secrets |

PRIV-01 through PRIV-06 are fully specified in [privacy.md](privacy.md) and are
mandatory final checks. Focused PRIV-02 transport/write-boundary probes run early
when implementing those components. Live endpoint tests are additional, optional
observations with their own dates; unavailable live access is recorded, never
silently substituted for a deterministic mock case.

## Evidence format

Use a sanitized per-run report with `case IDs`, `requirement IDs`, `date/time`,
`app/source hash`, `OS/architecture/toolchain`, `command or exact UI steps`,
`exit/result`, `expected vs actual`, `artifact paths`, `limitations` and
`next action for failure`. Persist only synthetic data. Requirements may stay
implemented awaiting verification; do not mark verified because a plan exists.
Final readiness needs all relevant case results plus packaged-artifact evidence.

### 2026-11-20 packaged privacy UI smoke

UAT 0.1.0-uat.20261120.4 ran against the exact packaged bundle on macOS 26.7.1
(25G241), arm64. Two synthetic chats, native thought display, code/file/image
cards, image generation, pending-draft discard on normal quit, and empty reopen
were observed. The corrected process-name trace captured 4,691 rows from before
LaunchServices open; monitored support and scratch diffs were empty, clipboard
unchanged, and canary search found no app-tree hits. Attachment and tagged
thought display were not verified. The trace showed seven RW opens to
`/dev/dtracehelper` and the sanitized TMPDIR root, with no content write calls.
This is partial PRIV-01 UI evidence only; it does not close PRIV-01 or R-12.
Details: [run evidence](../development/evidence/privacy/20261120-131606-priv01/)
and [the code-health report](../development/evidence/code-health-20261120/report.md).

### 2026-11-20 packaged privacy UI follow-up

The exact UAT 0.1.0-uat.20261120.4 package completed two synthetic chats and
mock image generation, discarded an unsent draft on normal quit, and reopened
empty. Native-thought disclosures and code/file/image cards appeared. The
synthetic attachment drag did not attach a file; tagged-thought display remains
unverified. A 4,078-row process-name trace began before each launch; support
and scratch diffs were empty, clipboard was unchanged, and no app-tree canary
hits or write/create/rename/unlink calls were observed. This remains partial
PRIV-01 evidence. Details: [operator note](../development/evidence/privacy/20261120-132638-priv01/operator-note.md).

### 2026-11-20 packaged PRIV-01 UAT .5 rerun

The exact .5 bundle completed the operator-assisted harness on macOS 26.7.1
(25G241), arm64, Apple Swift 6.4. Two synthetic chats displayed native thoughts,
code, file/image URL cards; selected text containing `PRIVSCN-IMG` generated an
image. The unsent draft was discarded by normal quit and the harness relaunch
showed an empty session. The run exited 0 with 3,982 attributed trace rows,
empty monitored app-home deltas, unchanged clipboard and a clean app-tree canary
scan with the fixture allowlisted. The UI drag did not attach the synthetic file
and tagged-thought display was not verified, so PRIV-01 and R-12 remain open.
Details: [operator note](../development/evidence/privacy/20261120-143833-priv01/operator-note.md).

## Chat usability UAT extension — 2026-11-14

Use the existing case IDs for the approved extension: UI-03 checks grey thoughts
visible after completion and the hide preference; UI-04 checks compact layout,
long-thought streaming, reader scroll pause and Jump to Latest; UI-06 checks named
provider fields, multiple image profiles and independent selection; STATE-01/02
check new-chat inheritance; STATE-05 checks targeted historical regeneration.
IMG-01 checks “generate this image” and exact reply/selected-text prompts without
sending thoughts or full history. SAVE-01 and PRIV-03 cover image context Save,
selected UTF-8 text and complete offline HTML with embedded images, timestamped
names, cancel/no-output, atomic output and bounded memory. UI-08 checks exact
native selected-text menus, IME/Shift-Return, keyboard access and sidebar actions.
These are required stimuli, not claims of completed validation.


### 2026-11-15 provider-control/chat-polish UAT evidence

Existing UI-02/UI-06, STATE-02, THOUGHT-07, IMG-03 and provider configuration
contracts have additional scoped regression evidence in
[the correction report](../development/evidence/polish-20261115/report.md).
Selected valid draft previews/tests work despite unrelated invalid profiles;
additional native SD profiles test directly, fresh seeds distinguish image
attempts, and captured image prompts stay out of future LLM context. Packaged
GUI checked Qwen preview/test, SD direct tests, image attribution, chat-button
selection and compact thought/answer display with a white composer.
All 314 tests/37 suites passed serially; synthetic checks do not close real
provider, full privacy trace, minimum-OS/Intel, quarantine or IME acceptance.


### 2026-11-15 combined-image and presentation correction evidence

Existing THOUGHT-07, IMG-03, API-01, UI-06 and state/cancellation contracts have
additional evidence in [the real-local-model report](../development/evidence/combined-image-20261115/report.md).
The exact compound ant-and-coffee request completed on real local Qwen and SD
through the packaged app. Delivery pointer open/close and native Escape passed;
real short-reply newline spacing, HTTP editor removal, compatible settings load,
captured image destination and stale/canceled follow-up rejection were checked.
Final full suite: 323 tests/40 suites, exit 0. All canonical requirement statuses
retain their earlier production acceptance limits.


### 2026-11-15 defaults and contextual-image batch evidence

Existing STATE-02, API-01, IMG-01/IMG-03, UI-06, CFG and cancellation/resource
contracts have scoped evidence in [the delivery report](../development/evidence/contextual-batch-20261115/report.md).
Default changes clear prior same-type choices, survive Save/restart and respect
Cancel. Visible saved global/task instructions match real request hashes. Final
Qwen/SD butterfly-story and whole-chat sequence produced six retained images
(3+1+2), matching prompts within batches and six different seeds. Final 335 tests
/43 suites pass. Metadata-only relay and synthetic GUI evidence do not close
full production privacy, minimum-OS/Intel, quarantine or real IME acceptance.


### 2026-11-15 bare image-follow-up correction evidence

IMG-03 and existing contextual routing/cancellation contracts gain scoped evidence
in [the exact-sequence report](../development/evidence/implicit-image-20261115/report.md).
Delivery .6 real Qwen/SD successfully completed “write a story about an ant
looking for home” → “make 3 images”, retaining three images with an identical
prompt hash and distinct seeds. Missing context/invalid counts preserve drafts;
quoted/negated/text-writing commands retain normal chat routing. Focused 17/4
and full serial 338/44 pass. Existing production acceptance gaps remain open.


### 2026-11-15 scene plans, FIFO queue and layout evidence

Existing IMG-01/IMG-03, STATE-02, API-01, UI-06 and composer/cancellation/resource
contracts gain scoped evidence in [the .8 delivery report](../development/evidence/scene-queue-20261115/report.md).
Real Qwen/SD passed the exact dog request and queued butterfly-story/forest/field
sequence, four distinct seeds, deleted queued task omission and unsent-draft
preservation. Native Return enqueue and divider 80-point drag/save/restart pass.
Max16 is covered by full store integration; final359 tests/48 suites pass.
Measured development counters are exported separately; no production acceptance
gap is silently closed. Original canonical requirement definitions remain intact.


### 2026-11-17 universal image action evidence

Existing IMG-01/IMG-03, API-01, STATE-02 and cancellation/resource/replay contracts
gain scoped evidence in [the tool-calling report](../development/evidence/image-tools-20261115/report.md).
Final 382/52 serial and56/11 focused tests pass. Real Qwen/SD covers exact singular
story reference, repeated and different scenes, direct dog subject, text-only
negative control, FIFO/draft preservation and native/structured protocols.
The live plain-count prompt-variation failure was fixed with required scene mode
and retested. Protocol/policy settings are visible. Canonical requirement
statuses remain unchanged; production privacy, minimum-OS/Intel, quarantine and
real IME acceptance remain open.


### 2026-11-17 block controls, capacity settings and image follow-up evidence

Existing UI-06, IMG-01/IMG-03, API-01, STATE-02 and privacy/resource/cancellation
contracts gain scoped evidence in [the control report](../development/evidence/chat-controls-20261117/report.md).
All407 unique tests complete through402 core plus5 native-gallery cases in
isolated processes; the incomplete aggregate attempt is not a pass. Native
real-model checks cover whole-block Copy/Delete with sentinel, low-limit warning,
reported context discovery, saved budgets and a normally completed long story,
exact prompt/different-seed repeat, preserved queued draft and all gallery inputs.
Prior production privacy/minimum-OS/Intel/quarantine/IME gates remain open.


### 2026-11-17 Z-Image Turbo provider evidence

Existing IMG-01 and UI-06 gain scoped provider evidence in
[the Z-Image Turbo report](../development/evidence/z-image-turbo-20261117/report.md).
The packaged UI discovered `z-image-turbo`, showed 512×512 and 9 steps, saved
the provider as the active image default, and completed the explicit provider
test with the returned image validated in memory. The ZIP passed CRC, all 10
payload hashes and packaged/fresh-extract signature checks. The focused suite
(72 tests/13 suites), isolated core suite (405/55) and separate gallery suite
(5/1) passed. This scoped run leaves the full IMG/SAVE and UI acceptance matrix,
privacy trace, minimum-OS/Intel and quarantine checks open.

### 2026-11-17 input, viewer and provider controls

UI-06/UI-08, CFG-02, STATE-02 and IMG-01 have native regression evidence in
[the control report](../development/evidence/input-provider-controls-20261117/report.md).
409 core tests/56 suites and 5 gallery tests pass; packaged GUI save-panel and
full privacy acceptance remain open.

### 2026-11-17 input/fullscreen follow-up

UI-06/UI-08, CFG-02 and IMG-01 have additional native regression evidence in
[the follow-up report](../development/evidence/input-fullscreen-20261117/report.md).
410 core and 6 gallery tests pass, including restored recall draft, Home/End,
zero writes during Settings edits and live gallery append without window change.
Attached Save-sheet visual interaction and full privacy/platform acceptance remain open.

### 2026-11-17 new-chat focus and optional history

UI-08 and CFG-01/02 gain regression evidence in
[the focus report](../development/evidence/input-focus-20261117/report.md).
Core411/56 tests pass, including disabled recall, legacy default, round-trip
and Cancel. Manual new-chat focus and Settings GUI acceptance remain open.

### 2026-11-18 settings and attachment follow-up

ATT-01..06, UI-05/UI-06 and CFG-02 gain scoped regression evidence in
[the attachment report](../development/evidence/file-attachments-20261118/report.md).
Focused27/3, core414/57 and gallery6/1 pass. Private-pasteboard routing and actual
serialized text/PDF canaries pass. Manual Finder/Settings GUI and remote model
interpretation remain unverified; full privacy/platform gates remain open.

### 2026-11-18 provider-decided capabilities

STATE-02/API-03/IMG-01 gain regression evidence in
[the capabilities report](../development/evidence/provider-capabilities-20261118/report.md).
Core414/57 and gallery6/1 pass. Legacy unsupported chat/vision overrides no longer
block model selection, admission or image serialization. Provider errors retain
the existing sanitized path. Live provider/GUI and full privacy/platform gates remain open.

### 2026-11-18 row controls, memory and status

UI-02/UI-06/UI-08, CFG-01/02, STATE-01/02/03 and API-06 gain scoped evidence in
[the status report](../development/evidence/status-memory-controls-20261118/report.md).
Core419/58 plus gallery6/1 pass. Native synthetic GUI verifies row icons, saved
confirmation and no-warning deletion, Save-only settings, live status and actual
process RAM. Queue waiting-time correction is covered by a final regression.
Full privacy/platform acceptance remains open.

### 2026-11-18 native status help and estimated throughput

UI-06/UI-08 gain scoped evidence in
[the hover report](../development/evidence/status-hover-20261118/report.md).
Final core421/58, gallery6/1 and focused7/1 pass; native .6 GUI confirms visible
help during live refresh, disclosed approximate tok/s and Speed-before-limit
order. The diagnostic SwiftUI-only attempt is not counted as a GUI pass.
Full privacy/platform acceptance remains open.

### 2026-11-18 output controls, tables and vector-source saves

UI-02/04/06/08, MD-01/02, IMG-03, SAVE-01/02 and CFG-01/02 gain scoped evidence in
[the output report](../development/evidence/output-controls-20261118/report.md).
Final core426/59, gallery6/1 and focused5/1 pass. Native .7/.8 GUI checked SVG
exact-byte save, source extensions, no vector delegation, final table viewport
and data visibility, avg/calibration, Cancel and Clear Chat to focused Chat2.
Full privacy/platform acceptance remains open.


### 2026-11-19 sidebar, composer status and concise-name correction

R-01/R-02/R-13 gain scoped evidence in [the sidebar/status report](../development/evidence/sidebar-status-20261119/report.md).
The packaged synthetic GUI confirms the sidebar brand placement, absence of the
upper-right New Chat action, stable Rename/Delete controls after changed-name
and same-name commits, title selection without edit mode, and status/Send
alignment at minimum width. The full suite passes 414 tests/56 suites; release
build, package, CRC, payload hashes and original/fresh-extract signatures pass.
Active-stream Stop/overflow, full UI/privacy matrix, IME, macOS 14, Intel and
quarantine acceptance remain open.


### 2026-11-19 compact empty transcript and blank-rename correction

R-01/R-02 gain scoped native GUI evidence in [the compact-empty report](../development/evidence/compact-empty-20261119/report.md). The final packaged candidate displayed an 88-point start prompt for an empty chat, aligned New Chat with the chat row icon column, and restored Open/Rename/Delete after a blank title was submitted; selecting the title opened the chat. Core 415/56, release build/package, ZIP CRC, payload hashes and signatures pass. No request was sent and no clipboard or saved settings changed.


### 2026-11-19 chat-pane layout and toolbar correction

R-01/R-13 gain scoped GUI evidence in [the chat-interface report](../development/evidence/chat-interface-20261119/report.md). The packaged app keeps the input at the bottom, shows the empty prompt in the flexible transcript region, reduces the toolbar gap, accepts separator drags, and renders Clear Chat/Export Chat as icon-only buttons. Full UI/privacy/platform acceptance remains open.


### 2026-11-20 code-health candidate evidence

For build `0.1.0-uat.20261120.4` on macOS 26.7.1 (25G241) arm64, the
synthetic GUI made one loopback chat request, one image-generation request and
one generated-image fetch. The exact packaged ZIP passed CRC, allowlist, all 10
payload hashes, external checksum, original/extracted signature and fresh
LaunchServices liveness/normal termination checks. This is scoped REL-01/02/03
evidence, not full release acceptance: the unfiltered test wrapper lacked a
final summary, full privacy and UI/IME cases remain open, macOS 14 and Intel were
not run, and quarantined first launch was not completed. Details: [code-health
report](../development/evidence/code-health-20261120/report.md) and
[package validation](../development/evidence/code-health-20261120/package-validation.json).


### 2026-11-20 image viewer fallback and verified UAT package

R-01/R-15/R-16 gain scoped evidence for UAT build `0.1.0-uat.20261120.5` on
macOS 26.7.1 (25G241), arm64. The gallery now safely resolves its screen when
there is no active key window; the open-gallery refresh regression passes.
`sh scripts/test-core.sh` passed all 440 discovered tests in 65 isolated runs,
with every completed count matched against test discovery. The release build and
package exited 0. ZIP CRC, allowlist, ten payload hashes, external checksums,
original/fresh-extract signatures and fresh-extract LaunchServices liveness for
five seconds followed by normal termination passed. Archive SHA-256:
`c76e24407517c93dadce6f3e5003ca5093e7d3813bcf54d35c66d85db85553aa`.

This is an ad-hoc-signed UAT candidate, not a normal public release. No Developer
ID Application identity is available, and the app is not notarized. Full
privacy/UI/IME, macOS 14, Intel and quarantined first-launch acceptance remain
open. Evidence: [code-health report](../development/evidence/code-health-20261120/report.md)
and [package validation](../development/evidence/code-health-20261120/package-validation.json).


## 2026-11-24 focused follow-up acceptance additions

These extend existing cases; verification status is recorded in the dated report.
SPEECH-05: context-click a thought with Speak thoughts off/on; Speak targets the
thought in both states, while exact selected speech and whole-answer policy remain.
CFG-01..04/UI-06: compare LLM editors, expand the shared limit help, observe separate
Image Generation Providers, edit sound toggle/threshold, Save/Cancel, export every
collection/credential and import a complete replacement. Invalid JSON/schema/range/
reference and nonregular inputs preserve current settings; restarting must not
restore removed providers. Agent CLI help/template/export/validate/import uses the
same format, refuses imports while GUI runs, makes no network calls and creates
0600 exports/config. API-06/STATE-04: one completion sound after a successful task
(including a batch) at threshold; none for failure, Stop, delete or stale callbacks.
IMG-02/API-06: return larger dimensions than requested within reserved capacity,
then exceed reserved/global capacity; accept the first and reject the second
before pixel materialization with an actionable notice and released reservation.


## 2026-11-24 image-count and parallel-memory regression additions

IMG-01/API-04: tool/structured/repeat plans accept 99 and reject 100 or invalid
counts; a complete serial 99-image synthetic batch retains fresh seeds and Stop
semantics. Only an exact legacy built-in policy migrates; custom instructions stay.
API-06/SPEECH-02/PRIV-02: at the unchanged 256 MiB default with retained synthetic
content, exercise image-before-audio and audio-before-image admission; return an
upscaled image during held playback and verify success inside the shared budget.
Cancel simultaneous synthesis/image work and verify every reservation is released.
Failed audio lease growth must preserve its old token and category/global bounds;
stale tokens must not release a resized lease. Native synthetic GUI should complete
an image while speech is actually playing, then Stop and Quit without staging files.


## 2026-11-24 configurable count, batch timing and TTS options

CFG-01..04/API-04: limit defaults99, validates1–99, persists only on Save; stale
16-image policy is superseded in the actual request, schema and captured parser.
Changing settings during an action does not change its accepted count.
STATE-04/API-06: ten distinct prompts retain one original batch clock and notify
once at final success, with no completion per prompt. Native sound asset parses
as100 ms; repeated play explicitly rewinds it.
SPEECH-02/05/UI-06: grouping2 preserves exact text while reducing provider request
count; grouping1 retains old segmentation and Voice Mode emits its first sentence
early. Voice-list GET honors captured path/auth/caps and releases reservations;
manual/current voice remains selected when discovered list starts with another
voice. Failure, invalid list and stale results leave selection/prior list intact.
Save/Cancel covers discovered choices and grouping. No startup GET or synthesis.


## 2026-11-24 live Speak and Settings continuity

SPEECH-04/05/STATE-04: context Speak on a generating answer reads from the
beginning; delayed source output produces waiting without empty synthesis; later
sentences and final remainder are read exactly once. Stop Audio cancels the reader
but lets generation finish; owner deletion/chat navigation/quit retire late speech.
Bounded Unicode cursor pages drain final output without loss or neighboring replies.
UI-06/SPEECH-01: open Settings while native speech plays; playback continues and
Settings exposes audio status/Stop. Numeric sentence and speed fields have visible
labels and valid ranges, with1.01 explained as1% faster; Save/Cancel retain their
existing semantics and do not mutate captured voice/speed. Physical capture is not
needed for these synthetic checks; include temporary-home and trace evidence.


## 2026-11-24 chat voice selector and hover names

SPEECH-01/04 and UI-06: with saved discovered voices, chat shows Voice beside
Dictate/Voice Mode, retains saved default and can select another discovered voice
for the next speech request. Verify exact voice sent; no automatic discovery or
preview. No list hides selector; provider/chat choices are isolated and removed
choices fall back. Active speech keeps captured voice. Session ends clear choices;
Settings remains unchanged. Native AX help for Dictate/Voice Mode/Stop matches
short current action names; other chat icon buttons have short hover help.


## 2026-11-25 draft reset and reply speech actions

UI-06/STATE-04: Clear Settings precedes Import/Export and removes every provider
from the draft; Cancel restores the original saved config. Import changes only
the draft. No repository save or chat disconnection until Save; explicit Save
commits the replacement. Export writes only the chosen visible draft file.
SPEECH-01/04/05: native reply controls appear while speech owns that exact message;
Pause retains decoder position, Resume continues, Stop removes controls and
retires late chunks. Paused time must not trigger the playback watchdog. Buttons
have native help; Delete is a trash icon with accessible name. Prefetch starts the
second bounded request during held first playback, never queues a third response
ahead, falls back at low memory and releases all leases on Stop/normal finish.
Source waiting/live final drain and Settings continuity retain prior guarantees.


## 2026-11-28 controls amendment — focused checks

Apply existing API-01/02/03/06, CFG-01/02/04, UI-03/06, STATE-03/06 and REL-01..04
to the changed contracts: temperature defaults to 1 with model override/explicit
omission; shared thinking choices serialize to the selected effort/boolean API;
unsupported Off is absent; picker defaults survive restart and save failures retain
committed settings; active snapshots are unchanged. Verify draft Save/Cancel,
supported-level validation and new fields loading from older settings.

Audio lifecycle checks cover reading/Voice Mode Pause/Resume/Stop, microphone
Mute/Unmute during capture, pending transcription, playback and immediate startup;
no muted capture is admitted and Stop releases budgets. Sample-based checks verify
silence delays of 2 and 4 seconds and the unchanged duration cap. Native synthetic
checks inspect visible chat/Settings controls and icon help. Physical-microphone
and real-provider listening remain separate operator checks when prerequisites
are absent. Preserve existing guide images and add an actual synthetic screenshot.


UAT2 follow-up for existing API-01/03/06, CFG-01/02, UI-06 and REL cases: verify
model-native Qwen3.8 off/low/medium/xhigh names/default and exact wire agreement,
legacy Off preservation, no visible Thinking label or generic Default chat row,
saved model choices and explicit wire omission behavior. Check actual visible
help repeatedly across buttons, while paused/status timers refresh, on disabled
controls and after returning from Settings; ensure focus/clicks remain intact.
A production-view test with synthetic capture must find one Voice Mode stop and
verify mute/finish/pause frames precede the voice picker. No real microphone input
is needed for that layout assertion; physical listening remains separate UAT.

### 2026-11-29 scoped Read Replies follow-up

Use synthetic TTS/chat streams: enable during generation, verify existing prefix
and future typed replies, Speak thoughts both states, no microphone/auto-send,
Pause/Stop and navigation cleanup. Check every model's temperature field and
wire default/override; API thinking metadata, invalid/missing fallback and manual
custom-name persistence. Native Settings clicks must expand via heading text,
and allow add/rename/remove without saving on Cancel. Preserve older guide PNGs.
Record exact packaged build/OS, native actions and privacy trace in
`docs/development/evidence/read-replies-20261129/report.md`. Historical broad gates
remain independent.

### 2026-12-02 — Saved speech preference

Verify Speak thoughts true and false across chat creation and repository reload;
older files default false. Native synthetic checkbox writes may add only the
default-false speakThoughts setting, with no content/audio persistence. Check
normal release0.2.6, fresh screenshots, annotated README and package integrity.


## 2026-12-04 theme and model-list acceptance additions

- CFG-02/UI-07: click header light/dark from Welcome, chat and Settings; verify
  immediate 0600 persistence and restart; Cancel keeps that explicit preference
  and discards unrelated draft edits. Inject a failed save and check rollback/error.
- API-04/UI-06: Fetch uses GET only; curated membership and overrides stay intact.
  Search the full catalog, add/remove selected and unselected models, open a
  model gear, edit overrides and remove a row. Save/reopen retains membership;
  Cancel restores it. No inference is needed to validate discovery.
- REL-02/DOC-02/DOC-04: every new ZIP requires README.html, the standalone
  provider configuration guide and validated settings example; verify manifest
  bytes and offline HTML images. No private settings or credentials may be shipped.


## 2026-12-05 appearance layout correction

UI-06/UI-07/CFG-02: no additional header row; native switch beside Export Chat,
or sharing the existing Settings footer on non-chat routes. Toggle both ways and
verify immediate persistence and thumb state. LLM provider editor contains no
Connection Test, synthetic preview or confirmation. Fetch/errors remain usable
without model inference. Inspect the actual packaged native layout.


## 2026-12-05 provider selection and language regression

UI-06: click each of two chat, two image and TTS/STT provider rows. Correct
profile-specific endpoint/model controls appear each time; switching rows never
contacts a provider or changes a default. Rename/delete remain separate.
CFG-01/API-04: old built-in English-only prompt/variation/action strings (16 and99)
upgrade to user-language/English-fallback guidance; custom/empty instructions stay
exact. IMG-01: Russian generated-image prompt passes through without translation.


## 2026-12-05 metadata and independent setup checks

UI-06/UI-07/CFG-02: switch remains in the same Settings footer on every route.
API-03/04/CFG-01: Fetch/Add and reload retain reported limits/thinking/sampling
metadata, modalities and parameter names, without guessing missing fields or
replacing overrides. Nested and root limits are conservative; invalid/bool/out-of-
range defaults and malformed parameter names remain unreported. Applying reported
sampling is explicit; Save/Cancel retain their existing contract.
DOC-02: a Luna subagent follows the shipped guide from a fresh isolated repository,
researches missing thinking data, validates/imports/exports and attempts a bounded
actual chat smoke. Distinguish metadata/config success from a completed answer;
short output caps that exhaust reasoning do not pass inference verification.


### 2026-12-05 — Thinking configuration and audio model identity

User authorizes Luna internet research and actual thinking-level configuration
for every local chat model, then production-app verification of that candidate.
Chat audio choices show profile and model, including resolved defaults and missing
configuration. Model-specific voice discovery is opt-in; voice choices follow the
selected profile/model and cannot carry across endpoint/model edits. Several
models use separate audio profiles. Actual results and limits are recorded in
`docs/development/evidence/thinking-audio-20261205/report.md`.


### 2026-12-06 — Divider and image controls follow-up

User requests repair of trembling input/output divider, provider/model image labels
without Default prefix, and conditional Guidance/Steps in chat and Settings.
Stable window-space drag deltas replace moving-local-coordinate deltas. Explicit
image support declarations share values with raw request JSON; unsupported controls
are hidden, chat Return saves defaults and captured requests remain unchanged.
The configuration skill is updated; no skill rehearsal or local-model test is
authorized for this cycle. Actual checks/build/limitations are recorded in
`docs/development/evidence/image-divider-20261206/report.md`.


### 2026-12-06 — Normal0.2.8 local-provider release checks

All6 configured chat models completed real app-core requests with selected thinking
defaults. Two TTS models produced decodable WAV; Whisper transcribed synthetic
audio without microphone capture. Native GUI exercised Inkling, mfluxible Z-Image
and Stable Diffusion, conditional controls, saved theme, fetched metadata and
speech pause/stop. Full545/78 and native44/5/memory30/4 checks pass; precise final
build/signature/archive/publication results and remaining gates are in
[the report](../development/evidence/release-20261206/report.md). Trace begins after
launch and filters only the test PID because the user's app remains running.


### 2026-12-16 — User-authorized local UAT amendment

R-03/R-10 use a model-row star to commit the provider and model pair via
defaultChatProviderID and selectedModelID. Verify Clear preserves nondefault
choices and the wider menu gear opens the selected model. Preserve inheritance.
R-09/R-04 use RAM wire thumbnails (768 → 512 → 320 → 192 → 96 longest side
when required) and estimate each image as 64 plus padded 16×16 patches,
excluding base64 text. Reserve the resolved output cap before trimming.
R-07 Match image takes one reference and a prompt, compares local 16×16 RGB
mean absolute error and ranks attempts. Send quadrant color hints ordered by
error from the best candidate through the captured prompt-only image API.
Stop on equal grid, failure, cancellation or min(5, image batch limit).
Keep attempts and the source draft attachment. Verify using synthetic images.

### 2026-12-16 — Vision-guided recreation correction (R-07, R-09)

Supersedes the local RGB search and special button. Ordinary Send with one
photo and explicit recreation plus turn count starts a serial session.
Ask locally for clarification when repetition is unclear, preserving the
photo for a short answer. Never silently reduce a requested count. Capture
the selected vision and generation routes. Analyze the source, then alternate
numbered generation and two-image review. Each review returns JSON review,
score (0–100) and prompt. Allow one format retry. Exclude intermediate
turns from ordinary chat context. Keep the highest-scoring prompt for
feedback and report the three best attempt numbers, earlier first on ties.
Verify 40-turn shorthand, 50-turn tail emphasis, clarification, Stop, late
callbacks and ranking. External vision providers receive both images.

### 2026-12-16 — Sent photo and score correction (R-07, R-09)

Show sent photos after the user text with sanitized basename and, when
resized, orientation-correct source dimensions -> actual first submitted
dimensions. Check multiple photos, unchanged sizes, enlargement and explicit
HTML export. Ask the judge for similarity_score (0–100), accepting legacy
score as fallback. Retain the numeric value per reviewed candidate in RAM.
Show the three best numbers and scores. Include the most recent scored
batch in later bounded chat history as text without its attachment bytes.

### 2026-12-16 — Candidate prompt visibility (R-07)

Each numbered recreation shows the exact prompt sent to the image provider
beneath its picture. Select part of the text or use **Copy generation prompt**
to copy it all. Explicit HTML exports keep each prompt with its candidate.
Verify differing prompts against the immutable generation requests. Exclude
the unused suggestion from the last review. No automatic clipboard write.

### 2026-12-16 — Composer and prompt presentation (R-07, R-13)

Ordinary images and loop candidates show the exact generation prompt beneath
the picture in smaller, secondary text with a thin vertical rule. Select the
text or use **Copy generation prompt**. With history enabled, start with Up
in an empty composer. Up and Down browse until you edit the recalled text.
End moves to the end of the current line. Shift+End extends the selection.
Verify typed drafts, multiline Unicode, empty lines, editing after recall,
ordinary image tool turns, batches and loop output. Omit paired duplicate
prompt bubbles while retaining distinct instructions and queued rows.
