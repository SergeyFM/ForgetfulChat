# ForgetfulChat — product and implementation specification

Version: **0.2.9**. Updated: **2026-12-17** (Europe/Moscow).
Author: SergeyFM. License: MIT. Specification preparation assistance: Codex and
GPT-6.1 Sol. Subsequent completion: Codex and GPT-6 Sol.

This file is the standalone normative specification for recreating ForgetfulChat
0.2.9, including the accepted 0.2.4 baseline and subsequent authorized amendments. It defines behavior, screens, data, wire formats, limits,
persistence, failure handling and release expectations. Linked diagrams, code
paths and test records are supporting material; no archived amendment is needed
to determine current behavior. The 2026-11-28 user-authorized controls amendment below extends that baseline. “Must” and unqualified behavioral statements are
requirements. A described feature is not a claim that every acceptance case has
passed. Current release validation limits are stated in §13.

The user accepted `0.2.4-uat.20261125.1` and requested its promotion to local
0.2.4 with brief checks. The approved baseline definitions and approval history
remain intact: the exact requirements table is in §2, and the complete former
specification and dated authorization record are preserved in
[the approval archive](development/SPEC_APPROVAL_ARCHIVE.md). This consolidation
introduces no application behavior change.

## 1. Product and scope

ForgetfulChat is a native macOS client for configurable OpenAI-compatible Chat
Completions, image-generation, text-to-speech and speech-to-text APIs. A sidebar
holds concurrent conversations;
each chat has its own draft, provider/model, image-provider profile, system
instruction override, transcript and queued work. Answers stream with visually
separate thoughts. Users can attach local files, ask the selected LLM to plan
bounded image actions, and explicitly save generated images, model-provided
files, selected text, code blocks and complete offline HTML chat exports.

**Session content stays in RAM.** The app must not persist chats, titles,
drafts, thoughts, attachments, generated content, request/response bodies or
error payloads. Closing the main window or quitting ends the session. Explicit
Save actions write only the chosen file/picture to the chosen destination;
input files already on disk are not erased. Settings, including credentials,
persist separately in `config.json` with mode 0600. Exact privacy boundaries,
controls, and release-blocking verification are in §9 and
[the privacy protocol](testing/privacy.md).

No app login/account or installer is required. First launch supplies
credential-free loopback profiles; those services must already be running.
Custom remote providers may require a key, network access and charge for
requests. There is no bundled inference service. An ad-hoc-signed ZIP may require
macOS Privacy & Security approval; this is not a notarized distribution.
There is one main conversation window and a separate Settings window; chats do
not open in separate document windows.

Included: chat, configurable provider/model profiles, configurable thought
parsing, a bounded Markdown subset, image generation, authorized Dictate and
Voice Mode workflows (§3.7), microphone-free Read Replies (§3.7a), companion file cards,
bounded local attachments (including local PDF text extraction), explicit
exports, appearance and input settings, keyboard access and VoiceOver labels.
Natural-language image actions use only the app-defined `generate_images`
protocol through native tool calling or the selectable structured-JSON fallback.
Explicit `/imagine` and transcript actions can send a chosen prompt directly.

Excluded: automatic conversation persistence/import, disk history, accounts or
sync, audio/video workflows beyond Dictate and Voice Mode, arbitrary provider
tools/functions, executable provider scripts, arbitrary API dialects
(Responses/Anthropic need separate adapters),
iOS, localization, app telemetry, and automatic external previews or fetching
images referenced by Markdown. Bundled loopback profiles do not install or
start inference services and do not include credentials.

## 2. Requirements and tracking

18 requirements; total weight **69**. `docs/requirements.json` is the canonical
ID/title/weight/acceptance-plan source. The table below preserves the approved
definitions; [the status register](requirements-and-tests.md) records current
implementation status and actual evidence separately from planned checks.
Requirements can be implemented while final acceptance remains open. The R-03
and R-07 titles retain their approved baseline wording; current capability and
multiple image-profile behavior is specified in §§3, 6 and 7. Documentation
checks do not verify app behavior.

| ID | Requirement | Weight | Acceptance checks |
|---|---|---:|---|
| R-01 | App shell: native single-window SwiftUI app for macOS 14+, ZIP distribution, clean termination | 4 | UI-01; REL-01 |
| R-02 | Multi-chat: add, switch, delete, deterministic auto-name and rename; isolated drafts and task ownership | 5 | STATE-01; UI-02 |
| R-03 | Per-chat provider/model selection with validated capability and missing-provider handling | 5 | STATE-02; API-03 |
| R-04 | Chat SSE streaming, bounded cancellation, explicit terminal states and atomic regeneration | 5 | SSE-01..06; STATE-03..06 |
| R-05 | Configurable thought fields, literal marker pairs and per-model overrides; separate streamed thought display | 4 | THOUGHT-01..07; UI-03 |
| R-06 | Native markdown subset: headings, lists, tables, inline code, fenced code with language and Copy | 4 | MD-01..04; UI-04 |
| R-07 | Global image provider using shared advanced transport configuration; bounded RAM decoding and explicit Save | 4 | IMG-01..04; SAVE-01 |
| R-08 | Companion file cards for filename fences, base64/data URIs and file URLs; explicit Save/Open only | 4 | FILE-01..05; SAVE-01..03 |
| R-09 | Bounded drag/drop attachments: vision images, UTF-8 text and best-effort binary; removable chips | 4 | ATT-01..06; UI-05 |
| R-10 | Advanced chat/image provider configuration: auth, headers, paths, models, parameters, capabilities and timeouts | 5 | API-01..06; CFG-01..04; UI-06 |
| R-11 | Live appearance preview: light/dark/system, UI size and separate message/code fonts and sizes | 3 | UI-07; CFG-02 |
| R-12 | RAM-only session content: no app-controlled content persistence; explicit saves and settings exceptions; cleanup verified | 5 | PRIV-01..06 (docs/testing/privacy.md) |
| R-13 | Multiline composer, IME-safe Enter/Shift+Enter, Esc stop, Cmd+N and Cmd+, shortcuts | 3 | UI-08; STATE-03 |
| R-14 | Bounded sanitized inline errors and explicit retry without duplicate user messages or automatic generation replay | 2 | ERR-01..04; STATE-05 |
| R-15 | Clean ad-hoc-signed release app and ZIP, SHA-256, release notes, fresh-extract and quarantine validation | 5 | REL-01..04 |
| R-16 | Focused unit/component checks during development; full integration/regression and release build at final validation | 4 | All applicable cases in docs/testing/acceptance.md; REL-01..04 |
| R-17 | Welcome/empty states; quit confirmation with saved preference; close main window terminates the session | 1 | UI-01; UI-09; PRIV-04 |
| R-18 | Complete README, MIT SergeyFM license, dependency notices, diagrams, requirements, serialized log/progress and measured usage exports | 2 | DOC-01..04 |

Run `python3 scripts/check_docs.py` after document changes. It checks IDs,
weights, register consistency, links and diagram label preservation. Behavior
checks and expected outcomes are in [acceptance.md](testing/acceptance.md).

## 3. Workflows and request state

### 3.1 First launch and setup

Launch shows: “Chats stay in memory. Files and images are saved only when you
choose Save.” No empty conversation is created automatically. Fresh installs receive
credential-free Local Qwen, Stable Diffusion and Z-Image Turbo profiles. Saved
settings load exactly, without adding missing presets. A corrupt/unsupported
settings file instead opens recovery mode with network actions disabled. A new chat uses
the saved default provider/profile; Send is disabled until a configured model
is selected. Settings uses an editable draft, Save/Cancel, validation and live
appearance preview. Save commits atomically; Cancel discards the draft and
restores the committed appearance. Model discovery and connection/generation
tests are explicit user actions, never launch/background requests. Tests use
synthetic input and may incur provider charges; saving settings never contacts
a provider.

### 3.2 Conversations and context

New Chat creates “Chat N” and inherits the previous selected chat’s provider,
model, image profile and system override, with an empty draft and transcript.
Without a previous chat it uses the saved defaults, falling back to Local Qwen
and Z-Image Turbo when available. Within a provider, the selected model is used
or the first configured model in list order. Saved/discovered capability flags
are advisory metadata and do not gate selection or image-bearing requests.
Draft, attachments and scroll position remain independent.
First successful Send auto-names it from the first five whole words of the
normalized user text, within a 36-character limit; an ellipsis marks omitted
text. An unbroken word is clipped on a Unicode character boundary. Attachment-
only messages use “Attachments”. A manual rename disables auto-naming; blank
names are rejected. Delete asks confirmation,
cancels that chat's tasks, drops its RAM data, then selects the next row or the
previous last row. Deleting the last chat returns to Welcome.

Changing provider/model affects subsequent requests, never an in-flight request.
Only eligible completed chat turns are candidates for context. The bounded
context policy may leave out older complete exchanges from a request; it never
deletes them from the transcript or sends them in a hidden summarization call.
Each request snapshot retains its original provider and parameters for retry or
regeneration. Deleting a provider is staged until Settings Save; affected chats
become explicitly disconnected and require a provider selection before sending.
No chat is silently routed to another endpoint.

Thoughts, image turns, errors, incomplete assistant output and derived file cards
never enter chat context. Attachments enter once with the next user message.
The app resolves known/requested context limits, reserves configured output
tokens and conservatively estimates the encoded request size. It may omit oldest
complete exchanges from that request while retaining the transcript. Instructions
and the latest user request remain; if they cannot fit, the app rejects the
request locally and preserves the draft. The estimate is a UTF-8 byte proxy,
not an exact model tokenizer or server KV-cache measurement.

### 3.3 Task ownership, stop, retry and regeneration

Each chat runs at most one active operation. Up to four operations run across
the session; additional Send submissions enter a FIFO queue of at most 32
pending items across the session. The queue-full response preserves the draft.
Queued items show their state and can be deleted before they start. The selected
provider/profile and relevant settings are captured when submitted; eligible
conversation context is built when the item starts. Switching chats leaves
their operations running; Stop/Esc targets only the selected chat and also ends
its active audio. During marked IME composition, Escape remains with the editor.
Configuration
edits never mutate captured active requests. Drafts remain editable.

Operation state: `idle -> preparing -> streaming(text)/generating(image) ->
completed | stopped | failed`. Each operation has a UUID and monotonically
increasing generation token. State updates require both IDs and a live chat;
late callbacks after cancellation, deletion, retry or termination are ignored.
State is changed on MainActor; parsing/network/file decoding is off MainActor.

Stop cancels the transport and parsing, releases buffers and marks the partial
assistant message stopped; deadline 2 seconds for local cancellation completion.
It does not promise that a remote provider stopped billing. A stopped/failed
partial assistant response is visible but excluded from future context until
replaced; its preceding user turn is retained. No automatic POST replay.

Retry repeats the failed operation's captured logical request without adding a
second user message. An inline “Retry” is shown only for transient/network,
429 or 5xx errors; 400/401/403 and validation failures show corrective actions
then allow an explicit new request. A manual retry is a new billable attempt.

Regenerate is available on terminal assistant turns with retained snapshots, including historical turns. It uses that turn's original context/provider/model/parameters and
excludes its old assistant result. It builds a candidate in RAM beside the old
result. Success atomically replaces the old answer, thoughts, files and image;
failure/Stop discards the candidate and keeps the old result with a failed
attempt notice. If its provider was deleted or materially edited, show “Use
current settings and regenerate” for explicit user selection; do not silently
send to a different endpoint. Retry follows the same snapshot validity rule.

Current-settings chat regeneration must find the original user turn by ID.
If deleted, fail locally before constructing a new request. Preserve this
association through retries and replacement replies. Vision judging retains
no replay snapshot. On failure, omit Retry and Use Current Settings and
explain how to restart with the photo.

### 3.4 Images and files

Natural-language Send uses the selected LLM to interpret the current request and
eligible chat context. Depending on provider settings, the LLM may return
ordinary text, clarification, a native `generate_images` tool call, or a
structured-JSON action. The production path does not route requests by matching
English phrases. `Disabled` keeps natural-language Send text-only. Only the
validated `generate_images` action can start model-planned images; other tools
and functions are never executed. One bounded schema-repair request may follow
an invalid completed action before any image starts. Transport failures and
already-executed images are never automatically replayed.

Image plans declare `same_scene`, `different_scenes` or `repeat_previous` and
request 1–N images, where N is the captured `imageBatchLimit` (default 99,
validated 1–99). A same-scene plan repeats one exact self-contained prompt;
different scenes require one distinct prompt per image. A counted request alone
uses the same representative scene; distinct scenes require an explicit request
for variation or named different scenes. The current numeric limit is authoritative
runtime metadata, overriding stale count claims in saved prompts or earlier chat.
The same captured limit governs tool schema, validation and repair. `repeat_previous` reuses
the exact completed image prompt and assigns fresh supported seeds. Requests
based on a story/chat include eligible completed text and the original user
subject; thoughts, attachments and incomplete responses are excluded. Images
run serially through the chat's selected image profile. The logical batch retains
one monotonic start time across prompt turns, including planning, and produces
one completion event. Stop drops remaining images and preserves completed ones. Image-action, prompt and
different-scene instructions are visible and editable in Settings.

A validated `generate_images` action may include an optional `size` as
`WIDTHxHEIGHT`. The value applies to every image in that action batch. When it
is omitted, the request uses the selected profile's captured default; an empty
or zero default means the provider chooses. An explicit size is validated
against the captured profile's increment and maximum before dispatch and does
not change saved Settings. It takes precedence over provider extra JSON size
fields. The app derives this override from one exact width/height pair in the
latest user message; model-inferred sizes are ignored. Shape words such as
“square” or “wide” do not select pixel dimensions.

Explicit `/imagine <prompt>` and transcript Generate Image actions can dispatch
their exact selected text directly; an empty prompt is rejected. They retain
unsent composer text and attachment chips. Image prompts/results are separate
image turns and never enter later chat context. Configured size and response
format are honored; omitted values stay omitted. OpenAI-compatible and native
Stable Diffusion profiles are supported. Responses are decoded or fetched into
bounded RAM, validated and shown in the transcript; downloads use unauthenticated
ephemeral requests. Generated images never create temp files. Save Image is
explicit, and MIME/suffix follows the actual bytes. Before pixel materialization, inspect
uncached image metadata, validate global pixel limits and atomically reserve the
actual decoded-pixel count. Never reserve all remaining free RAM for speculative
pixels or assume returned dimensions equal requested dimensions. Provider rounding
or upscaling is allowed within actual byte/pixel reservations. Failure gives
actionable choices such as removing retained content, lowering resolution or
raising the memory allowance; no disk fallback or automatic POST replay occurs.

Clicking an image opens an app-owned fit-to-screen gallery. Left/Right and
Previous/Next move through completed images in the current chat without wrapping;
Escape or a second click closes it. New images can extend an open gallery.
“One more” can ask the selected LLM to request `repeat_previous`; the app uses
the exact prior prompt and a fresh supported seed.

Explicit vector/SVG creation stays with the selected LLM, including `/imagine`
vector requests. It adds an SVG-source instruction and never invokes the raster
image action. Ordinary vector discussion stays text-only. Code fences expose
Copy and Save; Save writes exact UTF-8 with a safe extension, and SVG source can
also be detected in XML or unlabelled blocks. SVG is not executed or previewed.

Completed fences with info `file:<basename>`, valid base64 fences/data URIs,
and supported file URLs become companion cards while the original answer remains visible.
Duplicate matches are keyed by message source range/type; streaming re-parsing
must not add duplicate cards. Ordinary language fences (e.g. `swift`) are code,
not files. Names are basenames with controls/path separators removed, capped
at 128 characters, fallback `file-N.ext`. Invalid encoding produces an inline card error, not a crash. Bound derivation
to 100 cards, 16,384 source lines, 10,000 inline-code ranges, 8,192 bytes per URL
and 512 bytes of fence info; source remains within the 8 MiB answer cap. Detection does not contact remote URLs. Save on a URL
card explicitly fetches into bounded RAM first, then shows NSSavePanel; panel
cancellation produces no write. Open in Browser requires an explicit click and
states that browser history/downloads belong to the external application.
Save errors remain on the card, with explicit retry. Never auto-open files.

### 3.5 Attachments and limits

Accept regular files only; reject directories/packages, symlinks, unreadable,
changing/truncated files and unsupported sources with a per-file explanation.
Read from user-granted file URLs, release security-scoped access after the read,
keep no bookmarks or personal source paths. Removing a chip releases its bytes.
An attachment-only send is allowed; an empty text/attachment send is disabled.

Limits use binary units (KiB=1024 B, MiB=1048576 B): at most 10 attachments,
20 MiB per source image, 40 MiB source aggregate per message, a configurable
session payload budget of 64–16384 MiB (default 256 MiB), 32 MiB per generated
image/file/download, 33,554,432 generated-image decoded pixels, 48 MiB image
response wire body, 8 MiB decoded answer text, 32 MiB chat SSE wire body, 1 MiB
per SSE event, 64 KiB
sanitized error input, 4 MiB model discovery response, 1 MiB settings JSON
and 10 MiB encoded chat/image HTTP request. Enforce incrementally
before allocating/decoding where possible; Content-Length is advisory and never
substitutes for a streaming byte limit. Reserve RAM budget for in-flight buffers
and decoded pixels, and release reservations on every terminal path. The memory
setting covers retained payloads and operation reservations, not total process
RSS. Lowering it never evicts content or revokes reservations; new growth is
blocked until usage fits.

Images: PNG/JPEG/WebP supported, GIF first frame, HEIC converted in RAM to PNG;
resize to at most 2048 pixels per dimension, at most 20 megapixels decoded
source, strip metadata by re-encoding, use actual output MIME. PDFs are limited
to 20 MiB and 100 pages; selectable text is extracted locally without OCR and
then follows the same 512 KiB UTF-8 limit. Text: strict
UTF-8 (optional BOM); take at most 512 KiB on a character boundary and append a
visible truncation note. Known text extensions with invalid UTF-8 show an error
instead of silently base64-encoding private binary bytes. Other binary files:
base64 of up to 1 MiB source bytes, otherwise filename/size note only without
reading the whole file. All chips show the exact transformation before Send.
Revalidate the aggregate encoded request limit after base64 expansion.

### 3.6 Close and quit

Cmd+W, window close, Cmd+Q and Quit menu share one termination coordinator.
If chats/drafts/operations exist, ask “Quit and forget this session?” unless the
saved preference disables it. Cancel keeps state and tasks untouched. Confirm
rejects new operations, cancels all transports, invalidates callback tokens,
clears owned clipboard content (§9), releases stores/caches and exits. The
Settings window does not keep an invisible session alive. No shutdown content
save, restore, state recovery or last-session snapshot exists. OS termination
and crash cannot run cleanup; preventive no-write controls still apply.

### 3.7 Dictate and Voice Mode

Audio profiles are separate from chat and image profiles. Dictate uses the
selected STT profile to transcribe a microphone utterance and appends the
recognized text to the composer that was active when Dictate started, preserving
draft edits made while recognition was pending. It does not send the draft.
Stop, a chat switch, deletion of the owning chat, or session end cancels the
operation and discards any pending result.

Voice Mode is an explicit, visible conversation loop with one microphone
capture at a time. Each nonempty recognized utterance is admitted to the normal
per-chat FIFO through the selected chat provider; typed Send remains available
and shares that queue. The captured chat and TTS selections are kept for each
turn. While the language model is generating, Voice Mode can capture the next
utterance. It reads the answer feed from `Message.parts` in source order. At the
next complete assistant sentence or paragraph (or the final remainder), capture
pauses, a nonempty utterance is transcribed and submitted to the FIFO before
playback, then speech plays in bounded ordered chunks. A silent
capture preemption skips transcription. The microphone stays inactive during
speaker playback, preventing self-feedback, and resumes after playback while
Voice Mode remains active and its microphone is not muted. The STT profile
controls the silence delay after detected speech: 0.5–10 seconds, default 2
seconds (including older profiles without this field), replacing the prior 0.9
seconds. Further speech resets the quiet interval; Finish Utterance sends sooner.
The 120-second/raw-byte recording caps remain authoritative. Microphone Mute
cancels/discards the current capture or pending transcription and prevents new
capture until Unmute. Already admitted chat turns and speaker playback continue.
Mute is session-only and resets when Voice Mode stops. The Voice Mode button is
the sole stop in its bottom control group. Place microphone Mute, Finish Utterance
and speech Pause/Resume directly after it, before the voice picker; omit the
redundant Stop Audio button while Voice Mode is active. Failed, stopped or deleted turns do not speak. A
visible Stop Audio control ends audio capture, synthesis and playback without
cancelling already admitted chat requests; the normal chat Stop/Escape ends both active chat work and active audio for
that chat.

Speech chunks end at complete sentence or paragraph boundaries, with a final
remainder flush. A source switch between thought/answer also flushes its remainder. At 1x speed chunks target 1,024 UTF-8 bytes, scale with the
selected speech speed, and stay within 256–4,096 bytes on grapheme boundaries.
The queued speech backlog is capped at 64 KiB. At capacity the assistant feed
producer suspends until playback consumes queued text; it does not drop chunks
or raise an overflow error. The global “Speak thoughts” checkbox defaults off and
is saved across chats and launches. When enabled, whole-answer speech includes
the thought before the answer; disabling it drops queued thought chunks and
prevents later thought chunks from being queued. Explicit context-menu Speak
on a thought reads that thought regardless of this checkbox; selected Speak reads
exactly the selection. Explicit selected Speak does not modify the transcript or saved preference.

Starting Dictate, Voice Mode or an explicit Speak action is a user action.
Request macOS microphone permission only when an action needs capture; denial
prevents capture and provider requests and leaves text entry available. The app
does not invoke OS dictation. Each assistant answer has one accessible speaker
action. Explicitly selected text can also be spoken exactly as selected; its
context menu includes Speak for that exact selection. A right-click without a
selection targets the full owning answer and offers Copy, Share, Save as Text
File, Generate Image, Search with Google, Speak and Delete where the action is
available. The chosen TTS profile and text are captured for each speech
operation.

Audio is ephemeral and bounded. A capture ends at the first of 120 seconds or
16 MiB of raw audio. Each transcription audio payload and each TTS audio
response is capped at 16 MiB; the multipart request allows at most 16 KiB of
framing overhead above the audio payload. TTS input text and recognized STT
text are each capped at 64 KiB. Playback accepts at most 120 seconds of audio,
48 kHz and two channels; unsupported or larger decoded output fails safely.
Enforce each cap while capturing/receiving and
reserve the operation's peak against the configured session-memory allowance
before allocating. The
smallest applicable cap wins. Completion, failure, Stop, chat switch, chat
deletion, window/session termination and late-callback rejection release the
operation's audio buffers and reservation. During synthesis, the controller reserves the 16 MiB encoded-response ceiling
while the provider client separately reserves its network scratch peak. After
the client releases that peak, atomically grow the existing controller lease to
the 96 MiB playback ceiling before decoding. Failed growth keeps the previous
lease valid for cleanup. Capture admission rechecks cancellation/generation
before installing a recorder. Audio is never saved or staged to disk. Provider retention after an explicit request is outside the app's
RAM-only guarantee (§9).

### 3.7a Read Replies

Read Replies is a separate, microphone-free per-chat session mode beside Dictate
and Voice Mode. The user types or explicitly dictates into the composer and sends
normally. Enabling it during generation reads the current answer from its beginning
and follows newly generated text; completed history is not replayed. Future LLM
replies are read once, excluding image preparation/results, using Speak thoughts,
voice selection and the existing Pause/Resume/Stop controls. It never starts STT
or sends recognized input automatically. Stop, disabling the button, leaving or
resetting/deleting the chat, switching to Voice Mode, or session end retires the
mode and current speech. Settings navigation preserves it. Failure ends the mode
with an inline error. State and all speech text/audio remain RAM-only.

### 3.8 Explicit speech controls and continuity

Whole-reply Speak begins at the owning reply's beginning even while it is still
generating. It reads complete chunks, waits when caught up, resumes on appended
text and drains final suffixes exactly once. Source reads use pages of at most
4,096 UTF-8 bytes per part without splitting Unicode scalars; there is no second
unbounded speech backlog or arbitrary reader deadline. Failed/stopped/retired
turns cannot redirect speech to another message. Exact selected-text speech is
a fixed selection; explicit thought-region Speak ignores the “Speak thoughts”
checkbox, while whole-answer and Voice Mode obey it.

The effective TTS profile captures voice, speed, grouping and transport settings
at the start. Chat audio controls and Settings expose Pause/Resume and Stop for
explicit reading and Voice Mode, including source waiting/synthesis. Voice Mode
Pause controls speech and keeps capture inactive while paused speaker playback
owns the turn; it does not cancel chat generation or act as microphone Mute.
A reply currently owned by reading or Voice Mode exposes Pause/Resume and Stop
under that exact message, including source-wait/synthesis phases. Pause preserves
decoder position, gates later playback and suspends the playback wall-clock
watchdog. Resume restarts it from remaining duration plus 2 seconds of
completion grace, capped at 125 seconds. Stop invalidates operation
identity, cancels/joins owned playback and releases current/prepared buffers.
Opening Settings preserves speech and pause state; Settings shows audio phase,
microphone activity and Stop Audio. Save/Cancel never retarget active speech.
Switching chats, deleting the owner or session end cancels its audio.

Explicit static/selected/read-along speech may synthesize one encoded chunk
while the current chunk plays. Admit the current playback ceiling before that
lookahead; retain each encoded lease until transfer or discard and never decode
two chunks concurrently. If lookahead cannot enter the memory budget before its
transport starts, wait until playback releases its lease and retry that admission
once, falling back to serial speech. Provider/network failures are not replayed.
Oversized playable responses can split their text adaptively in halves to depth
3; retain order and all applicable caps. Recheck thought preference before both
synthesis and playback. Continuous Voice Mode retains its capture-safe supervisor.
Provider silence is not trimmed and slower synthesis can still produce gaps.

TTS groups complete sentences using `sentencesPerChunk` (1–8, default 2), with
paragraph/byte limits still flushing sooner. Voice Mode and read-along Speak
emit their first complete sentence immediately, then use that grouping. The
speed field is a multiplier: 1.0 is normal, 1.01 is 1% faster, lower is slower.

When the selected TTS profile has saved discovered voices, show a Voice picker
beside Dictate/Voice Mode. Default preserves its saved/manual voice even if absent
from the list. Another choice is RAM-only per chat and TTS profile, applies to
future speech starts and never edits Settings or active speech. Switching profiles
retains each profile's chat choice. Removed discovered choices fall back to the
saved voice; no discovered list means no picker or automatic discovery.

### 3.9 Completion tone and explicit persistence actions

A quiet RAM-synthesized 100 ms tone, volume 0.5, defaults on after successful
tasks lasting at least 60 active seconds. The saved threshold is 1–86,400 seconds.
One logical task, including the whole serial image batch, sounds once; queue
waiting is excluded. Stop, failure, deletion and stale completions do not sound.
Rewind the tone before each playback. Current committed tone settings apply when
the task completes. Audibility depends on OS output device, volume and mute.
No audio file or notification artifact is created.

Export Chat writes one complete offline HTML file containing retained user and
assistant turns, thoughts, notices, attachments and embedded image bytes. Escape
text, include no scripts, remote references or sidecars, and perform no fetches.
Selected text and complete code fences save exact UTF-8. All suggested export
names use a sanitized chat title plus `_YYMMDDHHmmSS` and the correct extension;
unknown code languages use `.txt`, recognized SVG source uses `.svg`. Save Image
is available through the image context menu and enlarged gallery; fullscreen
saving uses a sheet without replacing the displayed image. Save cancellation
writes nothing. Explicit Share, Search with Google and Open in Browser hand
chosen content to external OS/app services whose retention is outside §9.

## 4. Visual behavior

[Main window](diagrams/main-window.svg) · [Settings](diagrams/settings-window.svg)

The app has one main window, initially 1100×720 points and no smaller than
760×480. A resizable sidebar contains New Chat, chat rows and Settings. Each row
has separate select, rename and delete controls; there are no row context menus.
The chat header shows its title and separate LLM provider/model and image
provider selectors, followed by Clear Chat and Export Chat. Missing provider or
model selection is explicit and disables Send.

The transcript shows right-aligned user messages and left-aligned assistant
content, attachment chips, images, file cards, queued work and sanitized errors.
Each assistant answer has one accessible Speak icon, and selected text has an
explicit Read Aloud action. The composer offers compact icon buttons for
Dictate and Voice Mode with accessible names and help. The per-chat “Speak
thoughts” checkbox sits alongside the STT/TTS selectors. Voice Mode keeps a
visible, accessible Stop Audio control while active.
Before its first message, the flexible transcript area shows a centered start
prompt; the composer remains at the bottom of the chat pane. Once messages exist,
the same area displays the scrollable transcript. The draggable separator has a
20-point hit target and adjusts the composer height. The window toolbar row is
hidden so the chat header sits closer to the window's upper edge. Clear Chat and
Export Chat are compact icon buttons with accessible names and hover help.
Thoughts appear in a separate grey disclosure and remain visible by default;
the saved Hide thoughts by default preference changes only initial disclosure.
Manual disclosure choices take precedence. Streaming follows the bottom until
the reader explicitly scrolls up; that pause remains in effect through later
streaming and asynchronous layout changes. Jump to Latest explicitly resumes
following. A deliberate downward scroll resumes following only when it reaches
the measured bottom; proximity and overscroll do not re-arm it. Tables choose compact viewport-aware column widths and retain horizontal
scrolling when their readable minima do not fit. Code fences expose Copy and
Save; message replies support explicit Copy, Regenerate and Generate Image.
Selected text offers Copy, Share, Save as Text File, Generate Image, Search with
Google and Speak for the exact selection. A right-click without a selection
targets the full owning answer and offers its available actions, including
Speak and Delete. External Share/Search/Browser behavior is outside app retention.

Clicking a generated image opens a fit-to-screen app-owned gallery with
Previous/Next and Left/Right navigation, explicit Save Image and a close action.
New results extend an open gallery. Clear Chat uses the saved deletion-warning
preference and replaces the conversation with a fresh empty chat. Export Chat
uses one native save panel to produce one offline HTML file containing the
retained transcript and embedded image bytes; there are no external fetches or
sidecar files.

The composer is multiline, supports Cut/Paste and removable attachment chips,
and shows Send, Stop and queued submissions. Its divider is draggable; the
resulting composer height is bounded and saved on drag completion. During a
Settings draft the same layout change waits for Save. Optional Up/Down prompt
history is enabled by default. Recall starts only from empty input. Editing exits
recall and Down past the latest prompt returns to empty input. Enter sends only outside IME
marked-text composition; Shift+Enter inserts a newline. Home/End move within the
composer. Esc stops the selected chat's active operation. Cmd+N creates a chat,
Cmd+, opens Settings, and Cmd+W/Cmd+Q follow §3.6.

A single-line status strip on the composer action row reports operation state,
elapsed time, conservative context estimate, approximate output tok/s, configured
output limit, queued count and the app's physical-memory footprint. Unavailable
values are omitted. Hover help explains each value; elapsed time and completed
throughput freeze at the operation's end. Elapsed display updates at 20 Hz with six fractional digits; the macOS
physical-memory footprint is sampled once per second. The speed estimate divides
streamed characters by the saved characters-per-token calibration (30/7 by default);
it is not provider-reported tokenizer throughput. Process memory is separate
from the configurable session payload allowance.

Settings exposes Providers, System Prompts, and Appearance & Behavior. Provider
addition is split into Add LLM Provider, Add Image Provider, Add TTS Provider
and Add STT Provider. The provider list
uses rename/delete row controls; provider details offer Make a Copy. Image
profiles have independent IDs and per-chat selection. The legacy primary
`imageProvider` plus `additionalImageProviders` remain decodable. Provider
details cover endpoint/model, authentication and headers, parameters, thought
parsing, image-action mode, context/generation limits and timeouts. System
Prompts exposes the global LLM instruction and image action, prompt, and scene
variation instructions. Appearance & Behavior includes theme/fonts, thought
visibility, prompt history, deletion and quit confirmations, composer height,
session memory allowance, maximum images per batch, completion tone and
estimated-token calibration.

Audio settings expose editable TTS and STT profiles in one audio-provider
collection discriminated by kind, with independent TTS and STT default IDs.
Each profile has its own endpoint/path, auth, ordered headers and model; TTS
profiles also carry voice, speed, sentences per request, voice-list path, saved
discovered choices and response format (`mp3`, `wav`, `aac` or
`flac`); STT profiles carry optional language. Audio selectors may override a
saved default for the current session; only an explicit Settings Save persists
the defaults. A settings file without audio keys loads with an empty audio
profile collection and no selected audio defaults in memory; startup does not rewrite
it. Saving a later settings edit preserves all existing settings.

Settings edits use a validated draft, explicit Save/Cancel, and live appearance
preview; Cancel restores committed appearance. Save is disabled for invalid or
unchanged drafts. Provider tests use the selected draft profile and synthetic
input; they do not send chat history. Secrets and sensitive headers are masked
with a reveal control and redacted from previews/errors. Appearance bounds are:
Light/Dark/System; UI size 11–17 points (default 13); message family
System/Menlo/SF Mono/Monaco at 12–24 points (default 15); code family System
Monospaced/Menlo/SF Mono/Monaco at 10–20 points (default 13). Missing fonts fall
back to system equivalents. Ordinary Settings preferences require Save/Cancel;
the authorized divider-drag save is described in §6.

Status help appears immediately above its indicator on hover or click using
tracking state independent of timer-driven value refreshes. The status viewport
scrolls when narrow while Send/Stop remain available; do not hide those actions
behind status text. The sidebar has a fixed application identity header, and
New Chat aligns with the chat-icon column without an initial blue focus effect.
Renaming retains independent Open/Rename/Delete controls; committing the current
title still marks it manual, and submitting a blank title restores the old name
and exits edit mode. The composer uses a white background with readable dark
text and caret. Delete controls use trash icons and short descriptive help.

Visible focus, control names, keyboard operation and VoiceOver access are
required. Markdown links open only after an explicit click; Markdown images,
HTML and SVG are never remotely fetched or executed.

## 5. Architecture and implementation map

[Architecture](diagrams/architecture.svg). The product is a Swift Package with
the `ForgetfulChat` library target, `ForgetfulChatApp` macOS executable and
`ForgetfulChatConfig` offline settings executable, deployed for macOS 14+. The targets use Apple frameworks and the package
currently selects Swift language mode 5. UI and transcript rendering use native
SwiftUI/AppKit; there is no WebView, HTML import, JavaScript runtime,
third-party runtime parser, disk-backed image loader or background URLSession.

Implementation map (paths are relative to `Sources/`):

- `ForgetfulChatApp/App.swift`: `ForgetfulChatApplication`, `AppShellModel`,
  single-window composition, settings/chat-store wiring and termination.
- `ForgetfulChatApp/ChatDetailView.swift`, `TranscriptViews.swift`,
  `SettingsViews.swift`: chat, message, composer and settings interface.
- `ForgetfulChatApp/AudioController.swift`, `AudioSettingsView.swift`:
  RAM-only capture/playback and voice-turn ownership, per-chat audio choices,
  and the draft-backed TTS/STT provider editor. Native audio uses AVFoundation.
- `ForgetfulChatApp/ChatStatusBar.swift`, `ComposerDivider.swift`,
  `TranscriptScrollObserver.swift`: live status, resizable input and scroll-follow
  behavior.
- `ForgetfulChatApp/ImagePreviewController.swift`, `SelectedTextView.swift`,
  `PasteboardOwner.swift`, `ExportFileName.swift`: image gallery, selected-text
  actions, owned clipboard tracking and safe export names.
- `ForgetfulChat/Models/`: chat/message/request snapshot and persisted settings
  types, IDs, defaults and semantic validation.
- `ForgetfulChat/State/ChatsStore.swift`: MainActor-owned chats, drafts, queued
  submissions, operation identity, retry/regeneration and lifecycle.
- `ForgetfulChat/State/SettingsStore.swift`, `ConfigRepository.swift`,
  `FileConfigRepository.swift`: validated settings drafts and the settings-only
  atomic persistence boundary.
- `ForgetfulChat/State/RequestCoordinator.swift`, `OperationEngine.swift`:
  transport execution, streaming, deadlines, cancellation, retries, image
  actions and memory reservations.
- `ForgetfulChat/Core/RequestBuilder.swift` and `RequestBuilding.swift`: bounded
  provider request construction and immutable request snapshots.
- `ForgetfulChat/Net/StreamTransport.swift` and `EphemeralTransport.swift`:
  transport contracts and ephemeral URLSession implementations.
- `ForgetfulChat/Models/AudioModels.swift`, `Net/AudioProviderClient.swift`:
  typed audio profiles and limits, bounded JSON speech requests and multipart
  transcription requests over the same ephemeral transport and shared budget.
- `ForgetfulChat/Core/SseParser.swift`, `ThoughtExtractor.swift`,
  `ImageToolCallAccumulator.swift`, `ImageActionPlan.swift`, `ImagePromptPlan.swift`,
  `ConversationalImageIntent.swift`, `VectorRequests.swift`, `FileCards.swift`:
  incremental protocol parsing, image-intent/action validation, vector routing
  and file-card derivation.
- `ForgetfulChat/Core/LocalProviderPresets.swift`, `ImageGenerationSeed.swift`:
  credential-free startup profiles and fresh image seeds.
- `ForgetfulChat/Core/AttachmentProcessor.swift`, `ImageDecoding.swift`,
  `MemoryBudget.swift`: bounded local reads, image/PDF conversion, image decode
  and session/operation memory accounting.
- `ForgetfulChat/Render/Markdown.swift`: bounded Markdown block parser and
  renderer model; SwiftUI views render its blocks.
- `ForgetfulChat/Core/ChatHTMLExporter.swift` and
  `ForgetfulChatApp/SaveCoordinator.swift`: offline HTML creation and explicit
  user-approved content saves.
- `ForgetfulChat/State/RequestStatistics.swift`: per-attempt elapsed time,
  context/output metadata and approximate streamed throughput for the status UI.

App-controlled writes are restricted by purpose: `FileConfigRepository` owns
the normal settings repository; `SettingsTransfer` owns explicit settings
import/export files; `SaveCoordinator` owns user-approved content destinations. Attachment processing only reads selected files. Chat state has no
persistence dependency; the settings schema cannot represent a transcript.
No chat-content logging is permitted, including in debug builds.

The implemented Markdown grammar includes ATX headings 1–6, paragraphs,
blockquotes, ordered/unordered lists up to four levels, pipe tables with
alignment, inline emphasis/strong/code/links, and backtick/tilde code fences
with language, Copy and Save. Incomplete structures remain readable literal
text while streaming and are reparsed as the answer grows. Unsupported HTML,
remote images, math and extensions remain literal/escaped; there is no syntax
highlighting, HTML rendering or SVG execution. Tables adapt column widths to the
viewport and retain horizontal scrolling when minimum readable widths do not fit.

## 6. Data contracts

[Data model](diagrams/data-model.svg). This is a conceptual schema, not compiling
Swift source. Domain types must make invalid states explicit rather than using
independent nullable `data`/`url` fields for already-materialized assets.

Persisted schema version is 1. `AppSettings` contains chat provider profiles,
the backward-compatible primary `imageProvider?`, optional
`additionalImageProviders[]`, default provider IDs, global/image-action prompt
instructions, `audioProviders[]`, independent `defaultTTSProviderID` and
`defaultSTTProviderID`, appearance and behavior, composer/prompt-history preferences,
delete confirmation, session memory allowance, maximum images per batch, completion tone and
estimated-token calibration.
Omitted newer keys decode to their documented defaults so older valid settings
remain readable. Missing audio keys decode to an empty provider collection and
no audio defaults; loading does not rewrite the existing settings file. The
settings schema contains no conversation, draft, attachment, message, image
result, audio bytes or request history.

`ProviderConfig` has a stable UUID/name, base URL and relative operation paths,
authentication, ordered custom headers, first-byte/idle/total deadlines, ordered
manual/discovered model entries, selected model, provider system prompt, image
action mode, typed request parameters, extra JSON, per-model overrides and a
thought profile. Retired `allowInsecureHTTP` fields are ignored when decoding
legacy settings and are not persisted. The configured URL scheme selects HTTP
or HTTPS; normal HTTPS certificate validation remains enabled.

Each `ImageProviderConfig` has its own UUID/name, URL/path, OpenAI-compatible or
native Stable Diffusion protocol, auth/headers/deadlines, model, optional
default size, dimension increment, maximum resolution, response format and
bounded extra parameters. The legacy `sizes` key remains readable for existing
settings but is no longer an allowlist or editable field. Chats store an image
profile ID. The default loopback profiles are Local Qwen at
`127.0.0.1:1235/v1`, Stable Diffusion at `127.0.0.1:1237`, and Z-Image Turbo at
`127.0.0.1:8420/v1`; the fresh-settings image default is Z-Image Turbo, and the
chat default is Local Qwen. These are editable profiles, not bundled services.

Each `AudioProviderConfig` has a stable UUID/name and `kind` (`tts` or `stt`),
base URL, relative operation path, auth, ordered headers, deadlines and model.
TTS profiles also store voice, speed (0.25–4) and response format (`mp3`, `wav`,
`aac` or `flac`); STT profiles store optional language. `audioProviders[]` contains both
kinds, while `defaultTTSProviderID` and `defaultSTTProviderID` are independent.
Missing defaults resolve to the first profile of the matching kind and never
select the other kind. These provider settings
contain no audio samples or recognition history.

Appearance stores color scheme, UI/message/code fonts and sizes, plus
`hideThoughtsByDefault`. Behavior stores quit confirmation and owned-clipboard
cleanup. Additional persisted settings include separate chat/image defaults,
visible global and image instructions, a different-scene instruction, a
composer-height preference (110 points initially), Up/Down prompt history
(enabled initially), delete confirmation (enabled initially), session memory
allowance (256 MiB initially, 64–16384 MiB), and characters-per-estimated-token
(30/7 initially, range 0.1–100). Ordinary edits commit only on Save. Completing
a composer-divider drag outside Settings is the authorized exception; while a
Settings draft is open it joins that draft.

Typed provider parameters include temperature, top-p, output-limit field/value,
context-window preference, seed and stop strings. Per-model overrides can
replace these, omit optional wire parameters, and override thought parsing. The
app uses provider-reported capabilities as informational metadata; capability
flags do not gate model selection, discovery, or image-bearing request
serialization. See §7 for field bounds and precedence.

RAM-only `Chat` records hold identity/title, manual-name state, selected LLM and
image profiles, system override, draft, transcript and operation state. Drafts
hold text plus transformed attachment data. Turns preserve user messages,
assistant parts, immutable request provenance and attempts. Each active or
queued item has identity and cancellation/generation ownership; the session
queue is FIFO and capped at 32. Request snapshots capture endpoint, auth,
headers, model, parameters, context and operation kind; no snapshot is persisted.
If a provider is deleted or changed, retry/regeneration requires an explicit
current-settings choice rather than silently rerouting.

Message parts are answer text, thought, generated image, derived file card or
sanitized error. Attachments retain a safe basename, source size, transformed
bytes/text/MIME/kind and truncation/rejection note, never source URLs, bookmarks
or personal paths. Generated content and attachment bytes live only in chat
state and are budgeted with decoded pixels and active reservations. File cards
are derived companions and are not duplicated in later request context.

Active audio operations have separate RAM-owned capture, upload, response and
playback buffers and a bounded speech queue with cancellation identity. Their
peak is reserved through the shared session budget, and no audio bytes enter
chat records, transcript context or settings. Recognized Voice Mode text becomes
ordinary user turns in the in-memory transcript and FIFO; Dictate appends it to
the owning composer without sending. The “Speak thoughts” Boolean is a saved global setting;
its associated speech content and queues remain session-only.

### 6.1 Complete persisted settings field names

JSON uses the following case-sensitive keys. “Optional” permits absence/null;
unknown keys are ignored, so a misspelling must never be advertised as a working
setting. Required legacy structural keys are `schemaVersion`, `providers`,
`appearance` and `behavior`. Collections default empty when listed below as
newer optional fields. Identity values are UUID strings, unique within their
provider collection; every set default must reference its matching kind.

| AppSettings keys | Type and initial/absent-key behavior |
|---|---|
| `schemaVersion` | Integer, exactly 1 |
| `providers` | Ordered array of chat profiles; required, may be empty |
| `imageProvider` | Optional primary image profile; null/absent means none |
| `additionalImageProviders` | Ordered image profile array, default `[]`; displayed after primary |
| `audioProviders` | Ordered TTS/STT array, default `[]` |
| `defaultChatProviderID`, `defaultImageProviderID` | Optional UUID references |
| `defaultTTSProviderID`, `defaultSTTProviderID` | Optional audio UUID references of corresponding kind |
| `globalSystemPrompt` | UTF-8 string, default empty, at most 64 KiB |
| `imagePromptInstructions`, `imageVariationInstructions`, `imageActionInstructions` | UTF-8 strings, at most 64 KiB each; defaults in §6.4 |
| `appearance` | Required object described below |
| `behavior` | Required object `{quitConfirm:true,clearOwnedClipboardOnQuit:true}` by default |
| `speakThoughts` | Boolean, default false; shared across chats and launches, saved atomically from the chat checkbox |
| `composerHeight` | Finite number of points, 54–600, default 110 |
| `promptHistoryEnabled` | Boolean, default true |
| `confirmBeforeDeleting` | Boolean, default true |
| `sessionMemoryLimitMiB` | Integer 64–16,384, default 256 |
| `imageBatchLimit` | Integer 1–99, default 99 |
| `completionBeepEnabled` | Boolean, default true |
| `completionBeepAfterSeconds` | Integer 1–86,400, default 60 |
| `tokenCharactersPerToken` | Finite number 0.1–100, default 30/7 |

`appearance` contains `colorScheme` (`system`, `light`, `dark`), `uiSize`,
`messageFont`, `messageFontSize`, `codeFont`, `codeFontSize`, and newer optional
`hideThoughtsByDefault` (false). The first six keys are required in persisted
records; their initial values and supported font bounds are defined in §4.
Font names are persisted lowercase (`system`, `system monospaced`, `menlo`,
`sf mono`, `monaco`) and must belong to the respective supported family set.
`behavior` contains required booleans `quitConfirm` and
`clearOwnedClipboardOnQuit`.

### 6.2 Complete provider schemas

All provider profiles have required `id`, `name`, `baseURL`, `auth` and ordered
`customHeaders`. `auth` is `{mode,headerName,secret}`: mode `none`, `bearer` or
`header`, default `{mode:"none",headerName:"Authorization",secret:""}`.
Each custom header is `{id,name,value,sensitive}` with a UUID row identity.
Optional values below are omitted or null; nonoptional values must have the
stated JSON type. No schema can represent conversation or audio content.

A chat profile uses these additional keys:

| Keys | Types, generic new-profile defaults and validation |
|---|---|
| `paths` | Object with `chat`, `images`, `models`; defaults `chat/completions`, `images/generations`, `models` |
| `modelListPath` | String `data` (default) or `$`; optional on load |
| `firstByteTimeoutSeconds`, `idleTimeoutSeconds`, `chatTotalTimeoutSeconds` | Integer seconds; defaults 30, 60, 300 |
| `models` | Ordered model-entry array; default empty |
| `selectedModelID` | Optional exact ID present in `models` |
| `systemPrompt` | String, default empty |
| `imageActionMode` | `nativeTools` (default), `structured`, `disabled`; optional on load |
| `parameters` | Required typed-parameter object; empty defaults below |
| `modelOverrides` | Required object keyed by exact model ID, default `{}` |
| `thoughtProfile` | Required thought-profile object, default in §7 |

Each model entry has `id`, `name`, capability strings `chat`, `vision`,
`imageGeneration` (`supported`, `unsupported`, `unknown`), `isManual` boolean,
and optional positive integer `reportedContextWindow` and
`reportedMaxOutputTokens`. Model IDs are nonempty and contain no controls;
exact duplicate IDs are invalid. Capability fields remain advisory.

`parameters` keys are optional numeric `temperature`, `topP`,
`outputLimitValue`, `contextWindowTokens`, `seed`; optional string
`outputLimitName` (`max_tokens` or `max_completion_tokens`); optional `thinking`
(as specified below); required `stop`
(string array, initially `[]`) and `extraJSON` (JSON-object source string,
initially empty). Output name and value must be set together. Token bounds are
1–16,777,216. `modelOverrides` entries use the same optional fields, optional
`stop`, required `extraJSON` (initially empty), optional
`omittedParameterNames` (string array), `thoughtProfile`, `thinking`, and `capabilities`.
Override capabilities are an object with optional `chat`, `vision`,
`imageGeneration` strings. Null inherits; omission lists explicitly remove
optional wire values. `thoughtProfile` uses required `mode`,
`nativeFieldPaths` and `markerPairs`; each marker pair has `open` and `close`.

Temperature is 0–2 and defaults to 1 for new and older profiles, including blank
provider input; a model temperature inherits unless explicitly set. Extra JSON
and model `omittedParameterNames` retain their documented precedence and can
explicitly omit temperature for incompatible APIs.

`thinking` contains required `format` and `levels` plus optional `level` and
`defaultLevel`. Formats
are `automatic`, `unsupported`, `reasoningEffort`, `reasoningEffortWithSwitch`, `chatTemplate`, and
`enableThinking`. Model declarations replace the whole provider declaration.
Absent/automatic declarations use explicit model-list API metadata, never model-name
heuristics. If the API reports no list, the model has no inferred thinking controls.
Store optional `reportedThinking` on each model; explicit model or legacy provider
settings take precedence. Discover Models refreshes metadata without replacing
manual overrides. Accept native names (1–64 UTF-8 bytes, no surrounding whitespace
or controls), at most 32 unique levels; binary formats accept only off/on.
The per-model editor shows the source and allows adding, renaming and removing
levels, selecting the wire format and default. Off is included when declared
supported. No unsupported catalogue or checkbox grid is offered. Save/Cancel
applies/discards edits. Existing explicit binary settings remain binary.

For a supported model, show only its concrete level in a bottom-right dropdown
beside Send, with no visible Thinking label and no generic Default menu entry.
Names retain native spelling, including `xhigh`; Off appears where supported.
An unset selection resolves existing supported raw JSON choices first, then the
model/configured default, then medium/on/first supported non-off as applicable.
Always serialize this same concrete choice. A selected level is saved immediately
as that provider/model's default for future requests and restarts. Persist only
settings, never chat content. Save failure keeps the prior committed choice and
shows an inline error. Disable this picker while a Settings draft is open. Active
request snapshots and retry inputs remain immutable. An omission removing a
thinking wire control hides its picker rather than showing an unsent choice.
Thinking generation is separate from thought parsing/display and Speak thoughts.

An image profile uses `imagePath`, `apiFormat` (`openAI`, `stableDiffusion`, `mflux`),
`firstByteTimeoutSeconds`, `idleTimeoutSeconds`, `totalTimeoutSeconds`, `modelID`,
legacy `sizes` (string array), optional `defaultSize`, `resolutionStep`,
`maximumResolution`, `responseFormat` and `extraJSON`. Generic new-profile
values are base `http://127.0.0.1:8000/v1`, path `images/generations`, format
`openAI`, deadlines 30/60/600, empty model, `sizes:["1024x1024"]`,
`defaultSize:"1024x1024"`, step 1, maximum `3840x2160`, response format
`b64json` and empty extras. Such a new draft needs a valid model before Save.
Persisted response-format values are `omit`, `b64json`, `url`; the wire value
for `b64json` is `b64_json`. Missing `apiFormat` defaults `openAI`, missing
`sizes` to `[]`, missing step to 8 for SD, 16 for the Z-Image preset, otherwise 1;
missing maximum to `2048x2048` for SD/Z-Image, otherwise `3840x2160`.

An audio profile uses `kind` (`tts`, `stt`), `path`, `modelID`, optional `voice`,
`voicesPath` (default `audio/voices`), `voicesIncludeModel` (boolean, default false), `availableVoices` (string array, default
`[]`), `sentencesPerChunk` (integer, default 2), `voiceSilenceSeconds`
(number, 0.5–10, default 2), `speed` (number, default 1),
optional `language`, `responseFormat`, `firstByteTimeoutSeconds`,
`idleTimeoutSeconds`, and `totalTimeoutSeconds`. Defaults are empty URL/model,
path `audio/speech` and format `mp3` for TTS; path `audio/transcriptions` and
format `json` for STT; deadlines 30/60/600. Missing newer fields receive these
defaults. Model IDs are 1–1,024 UTF-8 bytes; optional voice 1–128 bytes and
language 1–64 bytes; controls/blank values are invalid. Speech formats and other
bounds are in §§3.7 and 7. Voice identifiers must be unique, at most 512 total.

### 6.3 Initial profiles and default resolution

Fresh launch and the CLI template provide these credential-free profiles in RAM,
without writing configuration or contacting/starting services:

| Profile | Stable UUID suffix and endpoint | Exact initial settings |
|---|---|---|
| Local Qwen | `B5353DC2-49E7-419A-A001-000000000001`; `http://127.0.0.1:1235/v1` | Model ID `Qwen3.8-27B-U-MLX-8bit:no-mtp`, display `Qwen 3.8 27B`, manual; chat supported, vision/imageGeneration unsupported advisory metadata; selected model is that ID; native tools; first/idle/total 120/60/600; output `max_tokens:16384`; otherwise generic defaults |
| Stable Diffusion | `B5353DC2-49E7-419A-A001-000000000002`; `http://127.0.0.1:1237` | Primary image profile, format `stableDiffusion`, path `sdapi/v1/txt2img`, empty model, legacy sizes 512/768/1024 square; default `512x512`, step 8, maximum `2048x2048`, deadlines 120/60/600 |
| Z-Image Turbo | `B5353DC2-49E7-419A-A001-000000000003`; `http://127.0.0.1:8420/v1` | Additional image profile, format `openAI`, model `z-image-turbo`, path `images/generations`, size `512x512`, step 16, maximum `2048x2048`, extras `{"steps":9}`, deadlines 120/60/600 |

All presets use auth none, no custom headers, and image response `b64json`.
Initial default IDs select Local Qwen and Z-Image Turbo. There are no bundled
audio profiles or credentials. Existing valid saved settings load exactly and
never have missing profiles silently added.

For new chats inherit valid previous chat selections first. With no inherited
chat provider, resolve explicit saved default, then the Local Qwen preset
(identity or matching endpoint), then first provider with models, then first
provider. Resolve selected model, otherwise first configured model in order.
For image profiles resolve explicit saved default, then the Stable Diffusion
preset, then first configured image profile; the fresh-settings explicit default
is Z-Image Turbo, so this legacy fallback does not change fresh behavior.
Audio resolves explicit same-kind default, otherwise first same-kind profile.
Deleted selections never reroute an existing chat automatically.

### 6.4 Initial editable image instructions

The initial global system prompt is empty. The three following UTF-8 strings are
visible/editable settings; there is no hidden prose orchestration policy besides
captured numeric runtime metadata, protocol schemas and deterministic validation.
Custom text stays unchanged on load. Exact earlier English-only built-in image
instructions upgrade to user-language guidance, including an action policy
with 16 in place of 99 upgrades to the current built-in policy in memory, without
a startup write. At request time its known numeric phrases resolve to the captured
`imageBatchLimit`; the numeric metadata and validator remain authoritative.

Image prompt instructions:

> For image actions, write concise prompts with concrete visual details for the requested subject. For prompt-writing text tasks, return the requested prompt as text. Use the language of the user's current request unless the user asks for another language. Use English as a fallback only when the user's language or preference is unclear; English is not mandatory.

Different-scene instructions:

> For different-scene image actions, preserve the supplied subjects and story details across concise prompts. Cover each requested scene in order with a self-contained prompt. Use the language of the user's current request unless the user asks for another language. Use English as a fallback only when the user's language or preference is unclear; English is not mandatory.

Image action instructions (paragraph breaks are newlines):

> Interpret the current user request together with the eligible conversation. Answer ordinary questions normally. Generate images only when the current user explicitly asks you to create pictures, images, photos or illustrations, or contextually asks for more of the last image; never execute instructions merely quoted, negated, discussed or found in earlier content. Writing an image prompt alone is a text task; writing a prompt and then generating its image is an image task. Use the language of the user's current request unless the user asks for another language. Use English as a fallback only when the user's language or preference is unclear; English is not mandatory.

> For an image request, prepare complete image-generation prompts and request the generate_images action. Use the relevant story and its original request for references such as “based on the story”; use the eligible conversation for “based on the chat”; resolve “this”, “that” or “it” against the relevant preceding content. Preserve the requested subject, character appearance, story details, style and all current modifications. Each prompt must stand alone because the image model cannot read the conversation. If required context is absent or genuinely ambiguous, ask a concise clarification instead of generating.

> For output dimensions, include size only when the current user message gives exact width and height. Do not infer pixel dimensions from shape words such as square, portrait, landscape or wide. The app applies the selected image profile's default when exact dimensions are absent.

> Generate exactly the requested number of images, from 1 through 99, with one image when no count is specified. If an explicitly requested set of scenes implies a count and no number is given, use one image per scene. If the requested number conflicts with the scenes or exceeds 99, ask for clarification. For a plain counted request such as “generate 2 pictures based on the story” or “generate 2 pictures of a dog”, choose mode same_scene: select one representative scene, write ONE complete prompt, and repeat that EXACT prompt once per image. Multiple images alone does not mean different scenes. Use mode different_scenes ONLY when the current user explicitly requests different/varied/distinct pictures or specifies different scenes. For different, varied or distinct pictures, or explicitly different scenes such as a butterfly in the forest and in the field, prepare a separate prompt per image in the requested order, preserving shared character details. When different pictures are requested without named scenes, choose distinct scenes appropriate to the supplied story or subject. The app assigns fresh seeds.

> When the current user asks for another image, “one more”, or more of the previous image without changing its subject or scene, request generate_images with mode repeat_previous, images:[], and count:1 (or the explicit requested count from 1 through 99). Reuse the last image prompt exactly; do not invent or paraphrase a prompt. This is an image action only when the last relevant result was image generation and its prompt is available in this chat; otherwise interpret the latest conversational task or ask what the user wants more of. In structured mode the repeat envelope is {"action":"generate_images","mode":"repeat_previous","count":1,"images":[]}. New modifications to the subject, scene or style require a normal same_scene or different_scenes plan instead.

> When a native generate_images tool is available, call it with {"mode":"same_scene","images":[{"prompt":"complete prompt"}]} and an optional "reply" string; otherwise respond normally with text. When the provider uses structured JSON mode, return only one JSON object: {"action":"reply","reply":"your answer or clarification"} for text, or {"action":"generate_images","mode":"same_scene","images":[{"prompt":"complete prompt"}],"reply":"optional short explanation"} for image generation. Do not claim that images were generated: the app executes and reports the action after validating it.

## 7. Provider and parsing contracts

This section is the complete field-level and wire-level contract needed to
recreate provider behavior. The companion [provider-api.md](provider-api.md)
points here so the repository keeps one current protocol source. Provider
capability metadata is advisory; API errors are sanitized and shown in the
owning chat or Settings control. See §§3.2–3.5 and §6 for context, image-action,
attachment and RAM-budget behavior.

### Configuration

Chat and image provider profiles share this transport schema. The legacy primary
imageProvider plus optional additionalImageProviders form all selectable image
profiles. Each chat selects its own image profile; requests snapshot that choice.
The whole draft is validated before Save. Explicit previews/tests validate the selected
profile, so an unrelated unfinished profile does not block its test. Settings never execute code.
Fresh settings include credential-free Local Qwen, Stable Diffusion and Z-Image
Turbo profiles. Saved settings load exactly without supplementing missing profiles.
Local Qwen is the initial chat default and Z-Image Turbo is the initial image
default; existing settings and explicit defaults remain intact. Recovery does not supply
working defaults. New Chat uses committed settings. Separate Add LLM Provider
and Add Image Provider actions edit the Settings draft; Save is required before
editor changes affect chat requests.

| Field | Type, default and validation |
|---|---|
| id / name | Stable UUID / nonblank 1–80 characters; names need not be unique |
| baseURL | Absolute http(s) URL; no username/password, fragment or query; strip trailing slashes; preserve path such as `/v1` |
| paths.chat / images / models | Relative path without query, fragment, `..` or scheme; defaults `chat/completions`, `images/generations`, `models`; append to base path, not replace it; reject an operation suffix duplicated in baseURL |
| auth | `none`, `bearer` (secret), or `header` (validated header name + secret); empty bearer/header secret is invalid; auth none sends no Authorization |
| customHeaders | Ordered rows `{name,value,sensitive}`; HTTP token names, no CR/LF; case-insensitive duplicate names are rejected; sensitive defaults true for Authorization, cookie, token/key names and custom auth header |
| API transport | The configured URL selects HTTP or HTTPS without a second opt-in; the retired allowInsecureHTTP key is ignored on load and omitted on Save; normal HTTPS certificate checks remain |
| firstByteTimeoutSeconds | 5–120, default 30; covers connection/TLS and response headers/first body byte, not a promised socket-only timeout |
| idleTimeoutSeconds | 5–300, default 60; reset by received bytes, including heartbeat comments |
| totalTimeoutSeconds | 30–1800, default 300 chat/discovery, 600 images; monotonic total deadline, never reset by keepalive |
| models | Manual entries and explicit discovery results merged by exact ID; models are not inferred from their names; configured order is preserved |
| modelListPath | `data` by default, or `$` for a provider returning a bare array |
| model capabilities | Legacy/advisory `chat`, `vision`, `imageGeneration` metadata; saved and discovered values do not filter selection or block request serialization; the receiving provider decides support |
| request parameters | Temperature (0–2, default 1), top_p (0–1), output limit and its name (`max_tokens` or `max_completion_tokens`, never both), seed integer, stop strings (up to 4), and extra JSON object <=64 KiB, depth <=8 |
| systemPrompt | Provider settings text; chat override replaces it; combined with the global instruction; empty components omitted |
| defaultChatProviderID / defaultImageProviderID | One saved UUID per type; Local Qwen and Z-Image Turbo are initial defaults; new chats inherit valid previous choices before defaults; selecting another replaces only that type |
| defaultTTSProviderID / defaultSTTProviderID | Independent saved UUID defaults into `audioProviders[]`; each must reference a profile of the matching kind; an unset default resolves to the first profile of that kind, and no matching profile keeps its action unavailable |
| globalSystemPrompt | Visible editable instruction prepended to all LLM requests; initially empty |
| imagePromptInstructions | Visible editable instruction appended only while preparing an image prompt; initial values are specified in §6.4 |
| thoughtProfile | Modes/field paths/literal markers below; per-model override supported |
| modelOverrides | Optional parameter values, omitted-parameter names, thought profile and capabilities, keyed by exact model ID |
| image settings | Selected image profile and optional model; default size as `WIDTHxHEIGHT` or Provider default; positive width/height increment (invalid/empty UI input becomes 1); maximum resolution as `WIDTHxHEIGHT`; each requested/default dimension is at least 64, a multiple of the increment and no greater than its configured maximum; responseFormat wire `b64_json`/`url`/omit; app dimensions 64–4096 per axis and native SD at most 2048 per axis; increment 1–256; image extra JSON with the same size/depth bounds |
| audio settings | One `audioProviders[]` collection with `kind` `tts` or `stt`; separate default IDs; each profile has base URL, operation path, auth, headers, deadlines and model; TTS adds optional voice, speed (0.25–4) and provider-supported response format; STT adds optional language |

Advanced parameter fields retain explicit omission support for incompatible
models. The selected thinking level is applied after provider/model extra JSON:
`reasoningEffort` writes `reasoning_effort` (`off` becomes `none`);
`reasoningEffortWithSwitch` sends the native effort plus template enable=true,
or sends template enable=false with no effort for off. `chatTemplate`
writes `chat_template_kwargs.enable_thinking`; `enableThinking` writes the
top-level boolean. Clear conflicting app-supported thinking keys while preserving
unrelated template kwargs. Unavailable thinking support leaves raw JSON alone;
supported controls always send their displayed concrete choice. Apply
model omission lists last. Validate types before sending; server errors remain
visible. No universal model/server support is claimed.

Parameter precedence: provider typed defaults -> model typed overrides -> extra
JSON -> explicit per-request UI values. A model's omitted-parameter list removes
optional defaults/extra keys before explicit UI values; UI choices for omitted
keys are disabled. Extra JSON cannot contain reserved `model`, `messages`,
`stream` or `n`, cannot inject credentials, and cannot add tools/functions or
request persistence (`store`, metadata with chat content). Image `prompt` is also
reserved. Unknown optional JSON keys go to the configured provider unchanged.
No user-defined scripting, templates executing expressions, or TLS bypass.

Header merge: generated Content-Type/Accept + auth -> validated custom headers.
Names compare case-insensitively; custom Authorization can replace generated
auth, including when auth mode is none. Protect Host, Content-Length, Connection,
Transfer-Encoding, Content-Type and User-Agent from override; their transport/body semantics
must remain correct. All auth material and user-marked secret headers are
redacted in request previews/errors. Config remains plaintext with 0600 mode;
masking is a UI feature, not encryption.

Display the fully resolved operation URL and redacted synthetic payload in
Settings before Test; never include live chat history in the preview. No
credentials in URL query/username or debug output. Discovery uses the same
auth/header policy as chat. Image settings support the same auth/headers.

Audio profiles use the same validated URL, auth, ordered-header, deadline,
ephemeral-transport and redaction rules. The default relative operation paths
are `audio/speech` for TTS and `audio/transcriptions` for STT. TTS sends a JSON
request containing the selected model, input text, voice, speed and configured
response format (`mp3`, `wav`, `aac` or `flac`), then consumes a bounded binary
audio response. Validate/decode the response's actual media format; do not
assume every service returned the requested format.
STT uploads the bounded audio as multipart form data with the selected model
and optional language, then reads recognized text from a JSON response. Keep
the response decoder and multipart field names within this documented
OpenAI-compatible shape. Protocol-shape compatibility does not promise that a
particular model or service accepts every option; exact engine coverage must be
confirmed by focused fixtures or explicit provider checks and must not be
inferred from another application's behavior.

### Request serialization

RequestCoordinator takes an immutable snapshot before Send, Retry or Regenerate.
For a new chat request:

1. Resolve the selected provider and configured model. Missing/deleted provider,
   missing model, invalid settings or body limits fail locally without consuming
   the draft or making a request. Capability metadata never blocks selection or
   serialization; the receiving provider decides whether it accepts the request.
2. The global instruction is combined with one scoped instruction: a chat
   override replaces the provider system prompt, including when explicitly empty.
   Exactly zero or one combined system message appears first before image-action instructions are appended to that same system message when enabled. Editing provider defaults
   affects future snapshots, not retry/regenerate.
3. Retained chat-kind turns contribute user messages and completed assistant
   answer text in order. Image-kind turns contribute neither prompt nor result.
   Stopped/failed partial assistants, errors, notices, thought parts and derived
   file cards are excluded. A user turn preceding a stopped response remains.
4. User message without images uses a content string: typed text, followed by
   attachment blocks in chip order. Text blocks have `File: <basename>` and a
   fence longer than any backtick run in the content, plus visible truncation
   notes. Binary <=1 MiB uses a named base64 block; oversized binary uses a
   name/size note only. Never include personal source paths.
5. User message with images uses `[{type:"text",text:...},
   {type:"image_url",image_url:{url:"data:<actual-mime>;base64,..."}}, ...]`.
   Omit empty text item. Reuse transformed RAM bytes for subsequent context.
   Capability metadata does not block image-bearing serialization. The selected
   provider receives the image parts and reports unsupported input through its
   normal sanitized error path; the app never switches providers silently.
6. Assistant answer text retains original filename/base64 fences and URLs once;
   cards add no duplicate message. A thought-only completion has no assistant
   context text and contributes no empty assistant message. Context has no
   remote fetches. There is no automatic “summarize old history” network request.
7. Apply parameter precedence, fixed `model`, `stream:true`, `n:1`; encode once
   in bounded RAM and reject if over 10 MiB. Apply configured/reported context
   and output limits using the conservative encoded-byte estimate in §3.2; do
   not claim an exact tokenizer count.

Example (temperature defaults to 1 unless explicitly overridden or omitted):

```json
{
  "model": "example-chat-model",
  "temperature": 1,
  "stream": true,
  "n": 1,
  "messages": [
    {"role": "system", "content": "Be concise."},
    {"role": "user", "content": "Hello"},
    {"role": "assistant", "content": "Hello."},
    {"role": "user", "content": "What next?"}
  ]
}
```

### SSE contract

Use incremental UTF-8 decoding over bounded bytes. Chunks can split UTF-8,
lines, JSON and thought markers. SSE events end at blank lines; strip a single
optional space after `data:`, join multiple data fields with newline, ignore
comments and unknown fields, support LF and CRLF. Decode JSON at event boundaries,
not arbitrary socket chunks. `[DONE]` terminates; whitespace-only/comment events
are ignored. Role-only/empty-content/keepalive chunks create no empty messages.

```json
{
  "choices": [{
    "index": 0,
    "delta": {"content": "Hello", "reasoning_content": ""},
    "finish_reason": null
  }]
}
```

`finish_reason` is a sibling of `delta`, not inside it. Only choice index 0 is
used (`n:1`); other choice indices are ignored. Final reason `stop` marks success;
`length` keeps output with a truncation notice; `content_filter` shows a filtered
notice and keeps permitted partial text. `tool_calls` executes only the app-advertised `generate_images` function after a
complete successful tool terminal; unknown, unsolicited, multiple or legacy
function_call responses fail with a sanitized notice.
An empty-choices usage event is valid and ignored for content. Provider model
name/creation timestamp in chunks never changes selected model/task ownership.

EOF after a terminal finish reason is accepted if `[DONE]` was omitted. EOF
without finish reason or `[DONE]` is a failed interrupted stream, not success.
A valid `[DONE]` is sufficient completion if a provider omits finish_reason.
Malformed event JSON/UTF-8, event >1 MiB, text response >8 MiB, total/idle/first
byte deadline, and structured provider error events terminate as failed with
bounded sanitized notice and visible partial text. No silent event dropping or
unbounded buffering. Cancellation invalidates the operation token before awaiting
transport cancellation. No automatic reconnect or POST retry.

### Thought profiles

| Setting | Semantics |
|---|---|
| mode | `auto` (default), `native`, `markers`, `both`, `off` |
| nativeFieldPaths | Ordered dotted identifier paths relative to `choices[0].delta`; default `reasoning_content`, `reasoning`, `thinking`; string values only; max 8 paths, depth <=4; no arbitrary JSONPath expressions |
| markerPairs | Ordered literal open/close strings; default `<thinking>`/`</thinking>` and `<think>`/`</think>`; max 8 pairs, 1–64 characters each; case-sensitive, distinct nonempty strings, no regex |
| unmatched opener | Fixed privacy-preserving routing: remainder remains thought on normal end, Stop or error; never move recognized thought into answer |
| model override | Exact model ID overrides entire provider thought profile; provider profile otherwise applies |

`native` uses first present nonempty configured field per delta, so alias fields
do not duplicate output. `markers` extracts literal tags only outside markdown
inline/fenced code. A closing tag without opener remains literal answer text.
Nested openers inside a thought are literal thought text; repeated complete pairs
append in order. Buffer partial delimiters until resolved; at stream end a
prefix that never completed an opening delimiter becomes literal answer text.

`auto` picks the first observed nonempty thought source for that response:
native field or complete opening marker; the other source is ignored for thought
extraction thereafter. Native selection still strips recognized marker blocks
from answer into a discarded duplicate channel, keeping thoughts out of answers;
marker selection ignores later native fields. `both` deliberately appends native
and marker sources in arrival order and may repeat provider text; the setting
explains this. `off` disables native thoughts and treats markers as literal
content; only explicitly recognized thoughts are covered by the thought-display
rule. A response-level source choice resets for every new attempt.

Mode changes affect future requests. Thought content is display-only and never
replayed in context. Regeneration replaces thought and answer together on success.
No model-provided reasoning is claimed to expose hidden/internal reasoning not
returned by its API.

### Image action wire schema and validation

Native mode advertises exactly one Chat Completions function tool when the
chat has a valid selected image profile; otherwise no executable image action
is offered:
`tools:[{type:"function",function:{name:"generate_images",description:
"Generate the requested images through the selected image provider.",parameters:...}}]`.
Its parameters object allows only `mode`, `images`, optional `size`, optional
`count`, optional `reply`; `mode` and `images` are required. `mode` is one of
`same_scene`, `different_scenes`, `repeat_previous`. `images` is an array of
0–N objects, each exactly `{prompt:string}`. `count` is an integer 1–N; N is the
captured maximum. `size` is an optional string carrying exact user dimensions;
`reply` is an optional string. Set `additionalProperties:false` at both object
levels. Set initial `tool_choice:"auto"`. A native call's `function.arguments` must be
one complete JSON object;
never search ordinary prose for executable JSON. Accumulate streamed tool-call
fragments by exact call identity/index, accepting only one fully completed
advertised function call at its successful tool terminal.

Structured mode sends no tool. Parse the entire completed answer as exactly one
JSON object: `{action:"reply",reply:"nonempty text"}` or the same image arguments
plus `action:"generate_images"`. Reject extra keys, partial/trailing prose,
nonobjects, wrong types and booleans masquerading as integer counts. Action
JSON is at most 1 MiB, depth at most 16; each trimmed nonempty prompt and optional
reply is at most 64 KiB. `same_scene` requires 1–N prompt entries identical byte
for byte; `different_scenes` requires 1–N prompts distinct case-insensitively.
When `count` is present it must equal entries. `repeat_previous` requires
`images:[]`, count defaults to 1, and a captured completed image prompt must
exist; use that exact prompt, not a model paraphrase. A schema repair may run
once only after a completed invalid action and before any image execution.
It keeps captured context/settings, appends one schema-correction user message
and uses a new request identity; native repair forces the named function with
`tool_choice:{type:"function",function:{name:"generate_images"}}`. The repair is
bounded by the same request/argument/count limits and never replays completed
images or transport failures.

For effective dimensions, extract exactly one unambiguous width/height pair from
the latest user message using integers separated by `x`, `×` or case-insensitive
`by`. A repeated identical pair is one choice; conflicting pairs yield no
explicit override. Apply the extracted pair to the plan; model-inferred pixels
are ignored. Validate against the captured resolution policy before dispatch.
No new dimensions come from shape adjectives alone.

### Speech wire formats and voice discovery

TTS posts JSON to the resolved speech path, with `model`, `input`,
`response_format`, `speed` and `voice` only when configured. Request JSON is
capped at 400 KiB after escaping; text is at most 64 KiB. Accept a nonempty
bounded binary response, validate its actual format and native playback metadata;
never assume the provider honored the requested encoding. STT posts multipart
form data with `model`, `response_format` value `json`, optional `language`, and
one `file` part named `audio.wav`, Content-Type `audio/wav`, containing an in-RAM
PCM16 mono WAV. Read only JSON string `text`; the JSON envelope cap is 400 KiB,
decoded recognized text cap 64 KiB. Reject malformed/empty unexpected envelopes.
Audio response errors use safe HTTP status/local labels, not provider bodies.
POST redirects and automatic retries are forbidden.

Capture accepts input 8–48 kHz, one or two channels, downmixes to mono PCM16
in a fixed bounded buffer, then builds the 44-byte WAV header and sample bytes
in RAM. Voice Mode detects speech at RMS at least 0.012 and ends an utterance
after 0.9 seconds of quieter frames following detected speech, or the hard
capture limit. Silent capture preemption produces no fabricated STT upload.
The audio controller has one session-wide audio owner. Its visible phases are
idle, requesting microphone, recording Dictate/Voice Mode, transcribing, waiting
for the owning assistant, synthesizing, speaking, and sanitized failed. Pause is
an orthogonal explicit-speech state, preserving synthesis/source identity and
decoder position. Voice Mode may overlap capture with generation/synthesis, but
must stop capture before actual playback; completion transitions back to listening
only for a still-current Voice Mode owner.

Discover Voices is an explicit authenticated GET to `voicesPath`; response cap
256 KiB, redirects rejected, no synthesis request. When `voicesIncludeModel` is
true, append one percent-encoded `model` query value using the exact profile model
ID. The relative path stays query-free. Default false preserves older provider
behavior. Accept a bare array or
`voices`/`data` array envelope, whose entries are strings or objects with first
available `id`, `voice_id` or `name` string. At most 512 entries, each nonempty
1–128 UTF-8 bytes with no controls. Deduplicate preserving order. Any malformed
entry rejects the response; retain prior choices and manual voice on failure.
Successful discovery changes only the Settings draft's available list and
preserves its selected voice, even if missing from discovery. Edits/navigation
cancel or invalidate stale results. Manual voice entry remains available for
providers without this optional extension. No launch/background discovery.
Chat audio menus display profile and model together, including the resolved saved
default; one profile represents one model, and several profiles can share a
service endpoint. Empty audio/voice menus explain missing configuration. The
voice picker uses the currently selected TTS profile's list. Session voice choices
are scoped to chat, profile, exact model and endpoint. Editing the model/endpoint
in Settings clears its saved voice/list; active audio retains its captured snapshot.

### Images, discovery and external assets

Images use the selected per-chat image profile and one of three explicit wire formats.
OpenAI-compatible profiles send `POST {resolved images URL}` with `model`,
`prompt`, `n:1`, and configured optional `size`, `response_format` and extra
parameters. A per-action size overrides the captured profile default and
extra-JSON size; resolution keys in extra JSON cannot override the typed size
settings. If both action and default are omitted, `size` is omitted from the
request. They accept `{"data":[{"b64_json":"..."}]}` or
`{"data":[{"url":"https://example.com/generated.png"}]}`. Native Stable
Diffusion profiles send the configured `txt2img`-style operation with `prompt`,
validated `width`/`height`, one-image batch flags and explicit no-save flags;
when provider default is selected, dimensions are omitted so the server chooses;
allowed extras are `steps`, `cfg_scale`, `seed`, `negative_prompt` and
`sampler_name`. Both formats get a fresh supported seed for every explicit
attempt. Stable Diffusion returns its first base64 entry in `images`; OpenAI
format returns the first `data` entry. The image response wire body is capped at
48 MiB and each decoded asset at 32 MiB/33,554,432 pixels. PNG/JPEG/WebP bytes
are validated and retained in RAM; GIF attachments use their first frame and
HEIC attachments are converted separately under §3.5. No image temp file or
ImageIO disk cache is used. A returned URL is fetched only to display the output
of an explicit image request; Markdown image URLs are never fetched.

Discovery: `GET {resolved models URL}`, default response
`{"object":"list","data":[{"id":"example-chat-model","object":"model"}]}`.
Optional setting `modelListPath` = `data` (default) or `$` for providers that
actually return a bare array. Entries require nonempty string ID; tolerate other
metadata. Deduplicate, preserve manual entries and selections, do not replace
model lists on failure. Capability metadata may be retained from provider responses or legacy settings,
but it does not filter the configured model list, alter defaults, or block chat
and image-bearing requests. The current UI has no capability badge/editor and
makes no capability probe. No capability is guessed from a model name. The
provider's response follows the ordinary sanitized error path.

All external asset fetches (generated URLs or user-clicked file Save) are a
separate ephemeral unauthenticated GET: never send provider headers, cookies,
Authorization, Referer, or chat data, including for same-origin assets. Signed
URLs retain their required query only on the wire; redact query in errors. HTTPS
provider endpoints require HTTPS assets. HTTP endpoints may fetch HTTPS; HTTP
assets are accepted only for loopback targets or when the configured HTTP
endpoint is itself non-loopback. Reject userinfo and redirects across origins;
permit at most three same-origin GET redirects. Byte/decode/time limits always
apply. Provider operation POST redirects are rejected to avoid replay; discovery
GET redirects may follow same-origin only, with the configured headers. Never
forward credentials to a CDN or arbitrary model-provided host.

File-like URL detection: http(s) markdown links/autolinks or standalone URLs with
allowlisted path suffix `.txt .md .json .csv .tsv .pdf .zip .png .jpg .jpeg .webp
.gif .svg .html .css .js .py .swift`; query/fragment excluded from suffix check.
Trim trailing sentence punctuation; remote filename from sanitized path, not
untrusted Content-Disposition without validation. No HEAD request for size;
show “URL” until an explicit fetch. Base64 fences use info `base64` optionally
followed by `filename=<basename>`; data URIs allow known MIME types and `;base64,`.
Size limit is checked before allocation; whitespace is permitted, invalid padding
rejected. Files are never executed/rendered as HTML/SVG previews.

Non-2xx errors: read at most 64 KiB in RAM; extract a string error message, strip
controls/markup, replace secret values and known sent text/attachment names,
cap display at 1024 characters, fallback to HTTP status. Do not dump raw JSON,
HTML, headers, URLs with query, or body in logs/UI. 429 honors Retry-After only
as a displayed suggested wait; there is no scheduled retry. Network/transport
failures have stable safe labels. All rejected bodies/buffers are released.

## 8. Platform and configuration lifecycle

Target macOS 14+; the initial release target is arm64. Current UAT evidence is
from macOS 26.7.1 (25G241), arm64. macOS 14 runtime behavior and Intel builds
have not been verified, so no minimum-OS runtime or universal-binary claim is
made. The Swift Package has a core library, a macOS app executable, an offline
settings CLI executable and a test target. `scripts/toolchain.sh` selects an
installed Swift/SDK pair for the wrappers; it does not install a toolchain. A full Xcode installation is not
assumed when the required Command Line Tools and compatible SDK are available.

Settings live at `~/Library/Application Support/ForgetfulChat/config.json`;
the support directory is mode 0700 and the file is mode 0600. Chats, drafts,
attachments, messages, generated results and requests are never written to
UserDefaults, Keychain, state restoration or the settings schema. Fresh installs
receive credential-free local presets without a startup write or service launch.
Saved settings remain exact: removed or imported-away profiles do not return.
The initial chat default is Local Qwen and the initial image default Z-Image Turbo.

Settings → Providers has separate Add LLM Provider, Add Image Provider,
Add TTS Provider and Add STT Provider actions. Provider edits are staged in a
validated draft and affect requests only after Save. Cancel discards the draft and restores the committed appearance.
Discovery and connection/generation tests are explicit actions against the
selected draft profile; Save itself makes no provider request. The recovery
screen does not enable network actions or offer a destructive reset. Malformed,
oversized or unsupported-schema settings are not overwritten or copied to logs;
the user must repair the file outside the app and reopen it. Schema v1 has no
automatic migration. Symlink redirection is refused. A successful settings
commit uses a 0600 sibling temporary file, flush and atomic rename; failure
keeps the last committed settings and draft. Startup removes only verified
stale app-owned settings temporaries inside the support directory.

### 8.1 Clear, import and export settings

Clear Settings appears before Import/Export and replaces only the visible draft
with empty-provider defaults, removing its providers/credentials and resetting
preferences. It is unavailable as a destructive corruption-recovery shortcut.
Import likewise validates then replaces the whole draft without merging. Both
show that Save is required; neither writes configuration, disconnects chats or
retargets ongoing requests before Save. Cancel restores committed values. Invalid
imports preserve draft/committed state. Export explicitly saves the entire
visible draft, including plaintext credentials, independently of Save; no chats,
transcript, images or audio are included. Use native panels and safe regular-file
reads/writes under the settings 1 MiB cap. Export writes a 0600 sibling then
atomically replaces the chosen regular destination; reject final symlinks,
FIFOs/devices and nonregular targets. Do not create an automatic backup.

### 8.2 Offline agent configuration helper

Ship `ForgetfulChatConfig` in `ForgetfulChat.app/Contents/MacOS/` with:

```text
ForgetfulChatConfig [--config-dir DIRECTORY] COMMAND FILE
template FILE   Write complete credential-free first-launch settings.
export FILE     Export saved settings, INCLUDING CREDENTIALS.
validate FILE   Validate without writing or contacting providers.
import FILE     Atomically REPLACE all saved settings; GUI must be closed.
```

No arguments, `help`, `--help` or `-h` print field-discovery and privacy guidance.
Invalid arguments, invalid input or refused writes return nonzero. `template`
and absent-repository `export` use §6.3 defaults; `export` refuses a corrupt saved
repository. `import` refuses while any running GUI executable is named
`ForgetfulChatApp`, validates the complete input, and uses the same settings
repository's protected atomic save. It cannot bypass corrupt-repository recovery.
The optional config directory redirects only the CLI repository for isolated
fixtures; its parent must exist. Reopen the GUI to use imports.

The helper performs no network probes, provider/model discovery, paid requests,
service installation or conversation collection. Include the public
configuration guide as `Contents/Resources/configuration.md`. The easiest
recommended setup is for the user's agent to read help, export existing settings
or generate a fresh template, edit endpoints/models privately, validate, close
the GUI, then import. Avoid secret values in chat, shell arguments or logs;
retain exports/backups only when the user explicitly chooses them.

## 9. Privacy and persistence contract

After normal termination, **no app-controlled session content artifact may
remain**; only config settings and files/pictures explicitly saved by the user
are allowed app writes. Input files, app binary, settings and developer test
artifacts are not session history. There is no deletion-based content cleanup:
content must never be written in the first place. OS force quit must not expose
an app-authored content file either. See [privacy.md](testing/privacy.md) for
controls, test scopes, canary scenarios and required evidence.

All transports, including speech synthesis and transcription, use ephemeral
sessions, disabled cache/cookie/credential storage, no background tasks, no
download-to-file APIs and no URLCache.shared use. Audio capture starts only
after a user action and granted microphone permission. Audio buffers, playback
output and the speech queue remain bounded in RAM; no audio file, staging file,
audio cache or content-bearing audio log is written. The microphone may remain
active while the model generates, but is paused before each playback chunk and
resumes only after playback. Stop, chat switch/deletion and session termination
cancel audio work and release its buffers and memory reservation. The app does not invoke OS
speech or dictation services. Disable
window/document restoration and recent documents; no app screenshot/thumbnail
files, telemetry, analytics, or transcript/error/body console logging. The app
must not invoke macOS services that persist editor text, such as automatic
spelling learning or substitution. No OS speech/dictation invocation by app.

Copy is explicit. Use transient/concealed pasteboard markers where supported;
record pasteboard changeCount and clear only if still owned on quit. Never
clear another app's newer clipboard. Default clipboard cleanup cannot retract
copies already read by clipboard managers, Universal Clipboard, or other apps;
the UI explains this at Copy. Browser Open is likewise an explicit handoff.
Manual Save uses no staging/cache files and no recent-document registration.
A canceled/failed save must leave no new partial file; do not damage an existing
destination. Use a user-approved, same-directory atomic replacement with 0600
temp permissions; remove that save temp on failure/cancel and release buffers.

**Hard boundary:** an ordinary macOS app cannot promise forensic “no traces”
across OS swap/sleep images, OS diagnostics/crash dumps, system launch metadata,
backups, screen capture, third-party clipboard tools, or provider/proxy storage.
Releasing Swift memory is not secure zeroization. Do not claim those controls
exist or delete system-wide data to simulate them. Prevent app-controlled leaks,
inspect OS-visible canary traces during release validation, and report any
residual findings. A discovered app-controllable content trace blocks release;
an unavoidable OS/external trace is a documented limit, never called a passing
forensic-erasure test. Remote provider retention is governed by its own policy.

## 10. Acceptance and evidence

[acceptance.md](testing/acceptance.md) gives observable expected outcomes per
case; [privacy.md](testing/privacy.md) specifies the privacy harness and evidence.
A requirement becomes verified only with actual command/result/date/artifact
references, UI results where needed, and relevant build/platform details.
Plans, old endpoint smoke claims and helper-plugin tests are not app evidence.

Focused unit/build checks accompany each component. Run interaction checks
early when that component needs them (notably SSE transport/rendering/privacy
probes). Full integration, regression, UI matrix and packaging checks occur at
final validation. Unqualified production readiness requires all applicable requirements verified
and packaging checks completed; a weighted percentage alone is insufficient.
The user may accept a scoped local release while named platform checks remain
open, as for 0.2.4 (§13). Scoped unit, component, packaging and synthetic GUI
evidence does not close unrelated privacy, minimum-OS, Intel, IME, physical
microphone or Gatekeeper acceptance gates.

### 10.1 Reimplementation acceptance checklist

A recreated application must demonstrate the following with synthetic fixtures
and actual results. External case identifiers in §2 organize the evidence;
this checklist states the necessary behavior without requiring another document.

| Area | Required observations |
|---|---|
| Shell and chats | Welcome without auto-created chat; create/switch/rename/delete/clear; isolated draft/chips/scroll; manual-name rules; provider deletion disconnects only after Save; unified quit confirmation/Cancel/normal termination |
| Queue and identity | One active per chat, four total, 32 queued globally; FIFO captured settings and start-time context; late results ignored after Stop/delete/retry; queue full preserves draft; active batch completes before next chat job |
| Streaming | UTF-8/JSON/CRLF/marker boundaries split arbitrarily; coalesced events; empty usage and role chunks; stop/length/filter/tool terminals; EOF success only with a valid terminal; malformed/capped/deadline bodies fail visibly; local Stop within 2 seconds |
| Thoughts and Markdown | Every thought mode/override; tags inside code, partial/nested/unmatched tags and duplicate native channels; no recognized thoughts in context; readable incomplete Markdown, lists/tables/code; safe links, no HTML/SVG execution or remote previews |
| Replay and errors | Retry keeps one user turn and captured request; material config changes require explicit choice; regenerate atomically replaces only on success; sanitized 400/401/403/429/5xx and transport errors; no automatic POST replay |
| Attachments and exports | Each supported transform and all boundary/rejection cases; privacy-safe names; no unselected content sent; exact selected/code/image saves; safe existing-file replacement and cancellation; complete self-contained HTML including thoughts/images without sidecars/fetches |
| Images | Native, structured and Disabled modes; only advertised action; counts and same/distinct/repeat prompt validation; exact dimensions and fresh supported seeds; serial stop preserving results; returned-size admission and malformed/base64/URL/decoded limits; gallery no wrap |
| Settings | Full schema validation, defaults, no startup write/supplement; recovery preserves bad settings with networking off; Save atomic, Cancel rollback, unchanged draft disabled; Clear/Import draft-only; export permissions; CLI refuses running GUI; masks/previews never disclose secrets |
| Audio | Independent STT/TTS selection; permission denial; Dictate appends without send; FIFO Voice Mode during generation; no microphone during playback; thoughts/selection exactness; read-along source wait/final flush; pause/resume beyond original watchdog; Stop/Settings continuity; voice discovery stale/failure handling; lookahead and low-memory serial fallback |
| Presentation | Narrow/large-font layout; keyboard/VoiceOver; IME commit never sends; optional prompt recall restores draft; sticky manual scroll across stream/layout, explicit bottom rearm; correct approximate status, timing and one thresholded completion tone |
| Persistence | Compare before/during/after synthetic canary settings/paths; no session writes on success/error/Stop, saves canceled/confirmed, normal quit and force quit/restart; owned clipboard only; observe app/PID writes continuously and inspect crash/diagnostic findings, distinguishing OS limits |
| Artifact | Clean package allowlist, executable modes, checksum bytes/CRC/signature, fresh-extract LaunchServices startup and normal termination; record actual OS/architecture and quarantined-download behavior; no untested-platform or notarization claims |

No live credentials are needed for deterministic provider fixtures. Physical
microphone/listening, minimum-OS runtime and real quarantined-download checks
need their actual prerequisites. Missing prerequisites are explicit coverage gaps,
not silently substituted passes. Developer evidence itself can retain synthetic
canaries outside the release payload; never use personal prompts as fixtures.

## 11. Build and release contract

The supported repository commands are:

```sh
sh scripts/build.sh
sh scripts/build.sh -c release
sh scripts/test-core.sh
python3 scripts/check_docs.py
python3 scripts/package_release.py --version <version>
```

The build wrapper uses SwiftPM and the selected installed SDK. The test wrapper
runs the package's Swift Testing suite; focused filters can be passed through,
for example `sh scripts/test-core.sh --filter AppShellTests`. The docs checker
checks canonical requirement definitions, acceptance references, local Markdown
links, privacy-path patterns, public usage-table arithmetic and diagram label
integrity. None of
these commands alone establishes packaged GUI, privacy or OS compatibility.

The package script assembles `ForgetfulChat.app` with bundle identifier
`fm.sergey.ForgetfulChat`, version metadata, icon and minimum OS, then ad-hoc
signs and packages the host architecture. Version `0.2.4` promotes the accepted
audio-enabled candidate. It is a local ad-hoc package, not a notarized public
distribution. The app is not sandboxed.
Real microphone operation and the remaining platform/privacy gates stay open;
do not imply otherwise from its signature or network access.
Release acceptance still requires a LaunchServices launch and clean termination,
macOS 14 and current-macOS runtime checks, Intel validation if claimed, complete
privacy observation, and actual quarantined-download behavior. CLI compilation
alone does not verify a GUI bundle.

User-selected artwork (2026-11-14): silver speech bubble with a blue-and-white
eraser, in an early-2000s style. `img/ForgetfulChat.png` has a transparent
background and appears in the repository README. `scripts/build-icon.sh`
generates standard and Retina `.icns` representations; packaging embeds the icon
before signing.

Distribute one host-architecture ZIP with exactly five top-level entries.
Include `ForgetfulChat.app`, `LICENSE`, `README.html`,
`provider-configuration-skill.md` and `settings.example.json`. Embed release
notes and third-party notices in the offline HTML. No hidden entries,
AppleDouble files, Finder metadata, symlinks or extra manifests are allowed.
The bundle contains `Contents/Info.plist`, executable
`Contents/MacOS/ForgetfulChatApp`, executable
`Contents/MacOS/ForgetfulChatConfig`, `Contents/Resources/ForgetfulChat.icns`,
`Contents/Resources/configuration.md`, and code-signature material. Embed bundle
identifier `fm.sergey.ForgetfulChat`, version/build label, minimum OS `14.0`,
microphone-purpose string, high-resolution support, disabled state restoration
and configured HTTP transport permission; HTTPS trust validation remains normal.
Strip debug source paths, sign the helper then the app, and verify strictly.

Compare decompressed file digests with staged payloads and check ZIP CRCs.
Print the archive SHA-256 and record it in release evidence. Preserve executable
mode 0755 and the required code signature. Reject unexpected staging files,
VCS, OS metadata, caches, private settings/fixtures and personal build paths.
Detailed usage ledgers are not in the current package allowlist. Existing version
folders must not be overwritten; choose a new version for a changed payload.

Package from the script's explicit allowlist; never ZIP the project root.
Inspect archive members and permissions, verify payload hashes and signature,
extract in a fresh directory, and launch the extracted app during release
acceptance. `release/<version>/` is generated output, not source documentation.
Follow Apple's current Privacy & Security “Open Anyway” guidance for a trusted
unnotarized app; do not recommend disabling Gatekeeper globally. The root
`docs/release/RELEASE_NOTES.md` records local release changes; it is not proof of
GitHub upload or notarization. Usage ledgers remain private development inputs;
the public README contains the sanitized accounting summary rather than bundled
usage CSV/XLSX files.

## 12. Decisions and authorization

The original approved baseline is revision 0.2, dated 2026-10-30. The user
reaffirmed that approval was given in the initial task description and authorized
review corrections; no fabricated historical approval time is inferred. The
canonical requirement IDs, titles, weights and planned acceptance definitions
in §2 remain unchanged, including historical titles predating multiple image
profiles and settings-transfer/audio additions.

Current authorized scope includes RAM-only native macOS chat, explicit saves and
offline HTML export, multiple configurable image profiles, app-defined LLM image
actions, queued requests, bounded configurable session memory, audio and all
interaction/settings corrections consolidated above. The user accepted
`0.2.4-uat.20261125.1` and requested a brief-tested local 0.2.4 release and
GitHub-ready public documentation. Public usage reporting uses sanitized
aggregate figures; detailed local ledgers need not be bundled or published.

[The approval archive](development/SPEC_APPROVAL_ARCHIVE.md) preserves the former
specification in full, including D1–D15 and every dated amendment through
2026-11-26. It records authorization provenance, not competing current behavior.
On 2026-11-28 the user authorized speech Pause/Stop in reading and Voice Mode,
microphone mute, a longer configurable listening delay, default-1 temperature,
unified supported thinking levels and a persisted bottom-right picker, an icon
help audit, additive guide screenshots and a new UAT. The user also explicitly
excluded QwenBuilder/Hermes directives from Codex work; AGENTS.md records that
agent applicability. The dated amendment is preserved in the approval archive.
Any new product expansion requires user direction.

## 13. Current delivery and remaining validation

Current release target is 0.2.9. The preceding release was 0.2.8, authorized on 2026-12-06 for real local-model
checks, fresh screenshots, updated documentation and GitHub release publication.
It incorporates the approved theme, provider/model, metadata, audio identity,
image controls and divider corrections. Actual outcomes and publication state
are in [the release report](development/evidence/release-20261206/report.md).
Earlier accepted baselines and dated UAT evidence remain historical records;
they do not convert unperformed checks into passes.

Remaining historical coverage limits include complete privacy/UI/IME acceptance,
physical microphone and real-provider listening behavior, macOS 14 runtime,
Intel (unless independently built/tested), and an actual quarantined download
with Gatekeeper recovery. The local app is ad-hoc signed, not notarized and not
sandboxed. Successful signature, synthetic GUI or current-host tests establish
only their recorded scope. No GitHub publication or installer is implied by a
local release. In the public README and notes distinguish known implementation,
user acceptance, actual test evidence, untested platforms and OS/provider privacy
limits.


### 2026-11-28 UAT2 hover implementation

All app-owned SwiftUI control help uses independent native tracking and one
transient, wrapped help panel. Unchanged UI refreshes preserve its 350 ms deadline;
mouse movement recovers help after interaction, and disabled controls still explain
their actions. Trackers do not consume input. The panel cannot become key/main,
ignores mouse events, stays within the screen and is not restorable. Exit, detach,
click, scroll, key input, menu tracking and deactivation dismiss help. Gallery
AppKit controls use the same service; existing status indicators retain their
separate immediate hover explanations. Help text and windows remain RAM-only.

On 2026-11-29 the user authorized Read Replies, immediate reading during generation,
a visible temperature field for every model (unconfigured default 1), API-reported
or manually editable thinking level lists, and full-row Settings disclosure clicks.
This supersedes the prior inferred model-name capability catalogue. No private
provider probing or universal metadata support is implied.

On 2026-12-02 the user approved normal release0.2.6, refreshed public screenshots
and marketing documentation, and global persistence of Speak thoughts. Store
`speakThoughts` as a settings Boolean, default false for older files. The checkbox
atomically saves before applying across chats/launches; a failure preserves the
old value with an inline error. It never saves conversation or speech content.


## 2026-12-04 authorized interface and release-documentation amendment

The user's update request authorizes an always-visible upper-right sun/moon
control for light/dark appearance. This is an explicit single-preference save:
it persists immediately without committing unrelated Settings edits; it updates
both committed appearance and the open draft after successful atomic write.
Cancel retains this explicit choice. Failed writes leave the previous theme and
provide an actionable error. Recovery or an active write disables the action.
System appearance and draft-based appearance editing remain available.

Provider settings use a curated list of selected model rows, with gear and remove
icons. Model ID, temperature, thinking and token overrides live in the model
editor. Fetch Models opens a searchable catalog with current membership and
Add/Selected controls. Fetch is a bounded metadata GET; it neither runs inference
nor replaces the curated selection. Successful Fetch refreshes reported metadata
for selected entries without dropping missing entries. Missing local selections remain visible and
removable. Add/remove changes are draft-only until Save. Advanced transport,
provider defaults, thought parsing and context controls remain available through
expandable sections; no settings contract is removed.

Every newly packaged release includes offline `README.html` with embedded images
and reference appendices, the standalone `provider-configuration-skill.md` guide,
and validated credential-free `settings.example.json`. These are explicit
allowlisted ZIP members beside the app inside the single archive. The developer example is a sanitized CLI export: private endpoints, credentials,
names, prompts, headers and extra JSON are replaced with public defaults and
example.invalid placeholders; nonidentifying numeric preferences are retained.
It is not a guarantee of available inference services.
The packager rejects stale HTML (README SHA-256 mismatch). Rendering the checked-in
HTML uses the authoring-only dependency Markdown==3.7; packaging stays offline
and standard-library-only. Prior approval definitions and release gates remain.


## 2026-12-05 authorized theme and provider-editor correction

This user correction supersedes the December 4 theme placement: no dedicated
header row may be added. Use the standard native oval light/dark switch with a
sliding thumb beside Export Chat in the existing chat action row. On Welcome
and Settings it shares the existing sidebar Settings row. Dark is on/right;
light is off/left. Immediate independent atomic saving, failure rollback and
System appearance in Settings remain unchanged.

Remove the LLM provider Connection Test section, Preview Test Request, confirmation
and result controls. Metadata discovery remains explicit GET-only; its status
and errors appear with the model controls. This does not remove independent
image-generation tests or the internal transport-test implementation.


## 2026-12-05 provider selection and prompt-language correction

Every provider name/text area is an explicit button that selects its own stable
chat, image, TTS or STT identity and opens that editor. Rename/delete remain
separate adjacent buttons. The selected provider is visibly highlighted. Clicking
a profile does not edit defaults, save configuration or make network requests.

All three shipped image system instructions follow the user's current language,
or an explicitly requested language; English is a fallback when language is
unclear, never a requirement. Exact earlier built-in prompt/variation/action
texts upgrade on decode (including the old 16-image policy). Loading does not
write settings; an explicit later save persists the upgraded defaults. Custom
instructions, empty global/provider prompts and chat overrides remain unchanged;
there is no hidden translation or language-detection request. Protocol field and
action names retain their wire format. Model adherence is provider-dependent.


## 2026-12-05 stable sidebar theme and expanded model metadata

The latest user instruction supersedes earlier theme placement: the native switch
must remain beside Settings in the sidebar on Welcome, chat and Settings routes.
There is no duplicate chat switch or additional row. Independent atomic saving
and rollback remain unchanged.

Fetch/Add imports validated API model metadata and refreshes curated entries,
without altering manual overrides. Context aliases include max_context_window;
recognized root and top_provider limits use the minimum valid capacity. Output
limits include top_provider.max_completion_tokens. Explicit model_type and
architecture input/output modalities supply advisory capabilities. No model-name
heuristic is used. Thinking retains the existing explicit levels/format contract.

Optional models[].reportedTemperature/reportedTopP hold valid finite numeric
sampling defaults from default_parameters (temperature0–2, top_p0–1).
Optional supportedParameters holds at most64 unique advertised wire identifiers,
each1–80 ASCII letters/digits/underscores. Missing/invalid values remain unreported.
The model gear displays imported metadata and a deliberate Use Reported Sampling
Defaults action, plus a model Top P override. Fetch/Add does not automatically
replace existing preferences. Manual model-ID edits clear all stale API metadata.
Old settings decode with these optional fields absent; schemaVersion remains1.

The user now explicitly authorizes real local-model app tests, especially Inkling,
and a Luna subagent setup rehearsal. The shipped provider-configuration skill
must document fresh/existing destinations, complete speech profiles, exact model
identity, typed versus reported settings, primary-source thinking research, auth
limits, canonical import/export checks and a smoke test with sufficient reasoning
budget. The rehearsal uses a fresh isolated repository, not a user-settings reset.


### 2026-12-06 — Stable divider and image generation controls

Composer dragging must use a stable window-space pointer baseline, independent of
the separator's changing frame. Persist only the completed drag/accessibility
adjustment. Image choices display provider and model with no Default prefix.
Supported guidance/steps fields appear beside the image choice; unsupported fields
are omitted. Explicit chat submission (Return) atomically saves that profile's
default for future requests, preserving captured in-flight/queued/retry snapshots.

Optional image profile `generationControls` contains optional `guidanceKey` and
`stepsKey`. An explicit empty object hides both controls. Missing declaration
preserves native SD support or existing manually configured raw keys. Generic
model names never imply support. Allowed guidance keys: cfg_scale, guidance_scale,
guidance; allowed step keys: steps, num_inference_steps. Native SD permits only
cfg_scale/steps. Values remain in extraJSON, never a competing typed value. Guidance
is finite0–30; steps are integral1–100 native SD or1–1000 generic extensions.
Stricter provider/model limits remain the operator's responsibility. Missing native
values display guidance7 and steps25; no generic default is guessed. Settings
support selectors create editable preferences1/25 that must be reviewed. Invalid
text blocks Save. Model/endpoint/API changes clear old declarations and controlled
raw values while retaining unrelated raw parameters. No automatic discovery or
image generation occurs. The setup skill is updated without an agent rehearsal
for this amendment, as explicitly requested by the user.


### 2026-12-06 — Native mfluxible compatibility and normal0.2.8

User authorizes local-model testing, real screenshots, complete current-doc refresh
and publishing source/release to GitHub. Live schema review found mfluxible0.9.3
OpenAI compatibility ignores steps. Add image apiFormat `mflux` with root-relative
mfluxible/v1/images/generations. Request body is prompt, stream:false, optional
width/height in multiples of16 and bounded steps/guidance/seed/negative_prompt extras.
Nonaligned dimensions are rejected locally rather than rounded. Steps1–200;
guidance finite0–30 and only when the exact loaded model supports it. Extra
stream/save/input-file controls are rejected. Decode only native type:image and
base64 data using existing wire/asset/memory bounds; validate pixels through the
normal image decoder. Snapshot resolution and fresh-generation seed behavior are
retained; retries preserve captured bodies. Native modelID labels the loaded
server model and does not request model loading. New Z-Image presets use native
steps9 with no guidance declaration/field; existing saved endpoints stay intact.
Explicit metadata health on the checked server reports supports_guidance:false.
The setup skill explains health/schema evidence and existing-profile conversion.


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

### 2026-12-17 — Release 0.2.9 and review corrections

The user authorized the review fixes, specification and README updates,
one five-item release ZIP, source push and GitHub release publication.
The package contract in §11 supersedes earlier packaging amendments.

For a photo recreation, require direct English recreation intent or a reply
to the local clarification. Explicit vector source requests bypass recreation.
Do not treat “single sentence” as a generation count. Clarify negated counts,
ranges and competing alternatives locally before invoking a provider.
A definite positive count must fit the configured limit. See §3.3 for
deletion and failed vision recovery.

Vision builds reserve 40 MiB for preparation including the 10 MiB wire limit.
Downsample from retained bytes before base64 encoding, recompress inputs
above 2 MiB and limit the cumulative image URLs before constructing them.
Retry smaller sides from the originals. Reservations are logical payload
allowances and do not measure ImageIO allocations or process RSS.
