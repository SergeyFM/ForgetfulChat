# Specification approval archive

Historical record, archived 2026-11-26. The following is the complete prior
specification, including its original approval statements, canonical table and
dated amendments. Its older descriptions and planned status are superseded by
[the consolidated current specification](../SPEC.md); this archive is not a
second current behavior contract. Relative links were rebased for this location;
otherwise the archived text is retained. The original pre-consolidation UTF-8
SHA-256 was `9406b227664458a9d135ed169df30c503140d3cf852f6f63c4b7224840be9489`.

---

# ForgetfulChat — specification

Status: Current behavior contract for 0.2.0 audio support, based on the approved baseline and user-authorized amendments. The 2026-11-22 scroll and speech interaction correction is authorized for follow-up and is not yet verified. Real microphone and full release acceptance remain open (§10, §13).
The original approval audit and amendment history are retained in §12 and the dated records following §13.
Approved baseline revision: 0.2 — 2026-10-30 (Europe/Moscow). Current
behavior consolidated through 0.2.0 audio support.
Author: SergeyFM. License: MIT.

The user states that approval was given in the initial task description and,
in the 2026-10-30 review follow-up, explicitly directs correction of all review
findings. This records the user's reaffirmation, not a newly inferred approval
or a fabricated historical timestamp. The approved baseline authorizes no
unrelated product expansion. Current behavior is consolidated in §§1–11; §12
preserves the authorization history. This consolidation describes implemented
behavior; it is not a new scope approval.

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
[the privacy protocol](../testing/privacy.md).

No app login/account or installer is required. First launch supplies
credential-free loopback profiles; those services must already be running.
Custom remote providers may require a key, network access and charge for
requests. There is no bundled inference service. An ad-hoc-signed ZIP may require
macOS Privacy & Security approval; this is not a notarized distribution.
There is one main conversation window and a separate Settings window; chats do
not open in separate document windows.

Included: chat, configurable provider/model profiles, configurable thought
parsing, a bounded Markdown subset, image generation, authorized Dictate and
Voice Mode workflows (§3.7), companion file cards,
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
definitions; [the status register](../requirements-and-tests.md) records current
implementation status and actual evidence separately from planned checks.
Requirements can be implemented while final acceptance remains open. The R-03
and R-07 titles retain their approved baseline wording; current capability and
multiple image-profile behavior is specified in §§3, 6 and 12. Documentation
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
checks and expected outcomes are in [acceptance.md](../testing/acceptance.md).

## 3. Workflows and request state

### 3.1 First launch and setup

Launch shows: “Chats stay in memory. Files and images are saved only when you
choose Save.” No empty conversation is created automatically. Fresh installs receive credential-free Local Qwen, Stable Diffusion and Z-Image
Turbo profiles. Saved settings load exactly, without adding missing presets. A corrupt/unsupported settings
file instead opens recovery mode with network actions disabled. A new chat uses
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
their operations running; Stop/Esc targets only the selected chat. Configuration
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

Regenerate is offered only for the latest assistant turn (text or generated
image). It uses that turn's original context/provider/model/parameters and
excludes its old assistant result. It builds a candidate in RAM beside the old
result. Success atomically replaces the old answer, thoughts, files and image;
failure/Stop discards the candidate and keeps the old result with a failed
attempt notice. If its provider was deleted or materially edited, show “Use
current settings and regenerate” for explicit user selection; do not silently
send to a different endpoint. Retry follows the same snapshot validity rule.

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
request 1–99 images. A same-scene plan repeats one exact self-contained prompt;
different scenes require one distinct prompt per image. `repeat_previous` reuses
the exact completed image prompt and assigns fresh supported seeds. Requests
based on a story/chat include eligible completed text and the original user
subject; thoughts, attachments and incomplete responses are excluded. Images
run serially through the chat's selected image profile. Image-action, prompt and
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
explicit, and MIME/suffix follows the actual bytes.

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

Completed filename fences, valid base64 fences/data URIs, and supported file
URLs become companion cards while the original answer remains visible.
Duplicate matches are keyed by message source range/type; streaming re-parsing
must not add duplicate cards. Ordinary language fences (e.g. `swift`) are code,
not files. Names are basenames with controls/path separators removed, capped
at 128 characters, fallback `file-N.ext`. Invalid encoding produces an inline
card error, not a crash. Detection does not contact remote URLs. Save on a URL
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
sanitized error input and 10 MiB encoded HTTP request. Enforce incrementally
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
Voice Mode remains active. Failed, stopped or deleted turns do not speak. A
visible Stop Audio control ends audio capture, synthesis and playback without
cancelling already admitted chat requests; the normal chat Stop control cancels
language-model work.

Speech chunks end at complete sentence or paragraph boundaries, with a final
remainder flush. At 1x speed chunks target 1,024 UTF-8 bytes, scale with the
selected speech speed, and stay within 256–4,096 bytes on grapheme boundaries.
The queued speech backlog is capped at 64 KiB. At capacity the assistant feed
producer suspends until playback consumes queued text; it does not drop chunks
or raise an overflow error. A per-chat “Speak thoughts” checkbox defaults off and
exists only for the current session. When enabled, whole-answer speech includes
the thought before the answer; disabling it drops queued thought chunks and
prevents later thought chunks from being queued. Explicit context-menu Speak
on a thought reads that thought regardless of this checkbox; selected Speak reads
exactly the selection. It does not modify the transcript or a persisted preference.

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
operation's audio buffers and reservation. Audio is never saved or staged to
disk. Provider retention after an explicit request is outside the app's
RAM-only guarantee (§9).

## 4. Visual behavior

[Main window](../diagrams/main-window.svg) · [Settings](../diagrams/settings-window.svg)

The app has one main window, initially 1100×700 points and no smaller than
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
history is enabled by default; editing recalled text exits recall, and Down past
the latest prompt restores the pre-recall draft. Enter sends only outside IME
marked-text composition; Shift+Enter inserts a newline. Home/End move within the
composer. Esc stops the selected chat's active operation. Cmd+N creates a chat,
Cmd+, opens Settings, and Cmd+W/Cmd+Q follow §3.6.

A single-line status strip under the composer reports operation state, elapsed
time, conservative context estimate, configured output limit, approximate
output tok/s, queued count and the app's physical-memory footprint. Unavailable
values are omitted. Hover help explains each value; elapsed time and completed
throughput freeze at the operation's end. The speed estimate divides streamed
characters by the saved characters-per-token calibration (30/7 by default);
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
session memory allowance and estimated-token calibration.

Audio settings expose editable TTS and STT profiles in one audio-provider
collection discriminated by kind, with independent TTS and STT default IDs.
Each profile has its own endpoint/path, auth, ordered headers and model; TTS
profiles also carry voice, speed and response format (`mp3`, `wav`, `aac` or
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

Visible focus, control names, keyboard operation and VoiceOver access are
required. Markdown links open only after an explicit click; Markdown images,
HTML and SVG are never remotely fetched or executed.

## 5. Architecture and implementation map

[Architecture](../diagrams/architecture.svg). The product is a Swift Package with
the `ForgetfulChat` library target and the `ForgetfulChatApp` macOS executable
target, deployed for macOS 14+. The targets use Apple frameworks and the package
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

There are exactly two app-controlled write boundaries: `FileConfigRepository`
for settings only and `SaveCoordinator` for a user-approved destination and
content. Attachment processing only reads selected files. Chat state has no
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

[Data model](../diagrams/data-model.svg). This is a conceptual schema, not compiling
Swift source. Domain types must make invalid states explicit rather than using
independent nullable `data`/`url` fields for already-materialized assets.

Persisted schema version is 1. `AppSettings` contains chat provider profiles,
the backward-compatible primary `imageProvider?`, optional
`additionalImageProviders[]`, default provider IDs, global/image-action prompt
instructions, `audioProviders[]`, independent `defaultTTSProviderID` and
`defaultSTTProviderID`, appearance and behavior, composer/prompt-history preferences,
delete confirmation, session memory allowance and estimated-token calibration.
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
the owning composer without sending. The “Speak thoughts” toggle is held only
in session memory and is not persisted.

## 7. Provider and parsing contracts

This section is the complete field-level and wire-level contract needed to
recreate provider behavior. The companion [provider-api.md](../provider-api.md)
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
| request parameters | Optional temperature (0–2), top_p (0–1), output limit and its name (`max_tokens` or `max_completion_tokens`, never both), seed integer, stop strings (up to 4), and extra JSON object <=64 KiB, depth <=8 |
| systemPrompt | Provider settings text; chat override replaces it; combined with the global instruction; empty components omitted |
| defaultChatProviderID / defaultImageProviderID | One saved UUID per type; Local Qwen and Z-Image Turbo are initial defaults; new chats inherit valid previous choices before defaults; selecting another replaces only that type |
| defaultTTSProviderID / defaultSTTProviderID | Independent saved UUID defaults into `audioProviders[]`; each must reference a profile of the matching kind; an unset default resolves to the first profile of that kind, and no matching profile keeps its action unavailable |
| globalSystemPrompt | Visible editable instruction prepended to all LLM requests; initially empty |
| imagePromptInstructions | Visible editable instruction appended only while preparing an image prompt; initial value asks for exactly one concise English prompt |
| thoughtProfile | Modes/field paths/literal markers below; per-model override supported |
| modelOverrides | Optional parameter values, omitted-parameter names, thought profile and capabilities, keyed by exact model ID |
| image settings | Selected image profile and optional model; default size as `WIDTHxHEIGHT` or Provider default; positive width/height increment (invalid/empty UI input becomes 1); maximum resolution as `WIDTHxHEIGHT`; each requested/default dimension is at least 64, a multiple of the increment and no greater than its configured maximum; responseFormat `b64_json`/`url`/omit; image extra JSON with the same size/depth bounds |
| audio settings | One `audioProviders[]` collection with `kind` `tts` or `stt`; separate default IDs; each profile has base URL, operation path, auth, headers, deadlines and model; TTS adds optional voice, speed (0.25–4) and provider-supported response format; STT adds optional language |

Advanced parameter fields may be unset/omitted so models that reject temperature,
size or response_format work. Values such as `reasoning_effort` can be supplied
through extra JSON; they are not arbitrarily interpreted by the app. Validate
JSON types before sending. Provider-specific parameter validation errors remain
visible. There is no claim that every setting is supported by every model.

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
Transfer-Encoding and Content-Type from override; their transport/body semantics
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
   Exactly zero or one system message appears first. Editing provider defaults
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

Example (optional temperature omitted if not configured):

```json
{
  "model": "example-chat-model",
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

### Images, discovery and external assets

Images use the selected per-chat image profile and one of two wire formats.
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
made. The Swift Package has a core library, a macOS app executable and a test
target. `scripts/toolchain.sh` selects an installed Swift/SDK pair for the
wrappers; it does not install a toolchain. A full Xcode installation is not
assumed when the required Command Line Tools and compatible SDK are available.

Settings live at `~/Library/Application Support/ForgetfulChat/config.json`;
the support directory is mode 0700 and the file is mode 0600. Chats, drafts,
attachments, messages, generated results and requests are never written to
UserDefaults, Keychain, state restoration or the settings schema. Fresh installs
receive credential-free local presets without a startup write or service launch.
Saved settings remain exact: removed or imported-away profiles do not return.
The initial chat default is Local Qwen and the initial image default Z-Image Turbo.

Settings → Providers has separate Add LLM Provider and Add Image Provider
actions. Provider edits are staged in a validated draft and affect requests only
after Save. Cancel discards the draft and restores the committed appearance.
Discovery and connection/generation tests are explicit actions against the
selected draft profile; Save itself makes no provider request. The recovery
screen does not enable network actions or offer a destructive reset. Malformed,
oversized or unsupported-schema settings are not overwritten or copied to logs;
the user must repair the file outside the app and reopen it. Schema v1 has no
automatic migration. Symlink redirection is refused. A successful settings
commit uses a 0600 sibling temporary file, flush and atomic rename; failure
keeps the last committed settings and draft. Startup removes only verified
stale app-owned settings temporaries inside the support directory.

## 9. Privacy and persistence contract

After normal termination, **no app-controlled session content artifact may
remain**; only config settings and files/pictures explicitly saved by the user
are allowed app writes. Input files, app binary, settings and developer test
artifacts are not session history. There is no deletion-based content cleanup:
content must never be written in the first place. OS force quit must not expose
an app-authored content file either. See [privacy.md](../testing/privacy.md) for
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

[acceptance.md](../testing/acceptance.md) gives observable expected outcomes per
case; [privacy.md](../testing/privacy.md) specifies the privacy harness and evidence.
A requirement becomes verified only with actual command/result/date/artifact
references, UI results where needed, and relevant build/platform details.
Plans, old endpoint smoke claims and helper-plugin tests are not app evidence.

Focused unit/build checks accompany each component. Run interaction checks
early when that component needs them (notably SSE transport/rendering/privacy
probes). Full integration, regression, UI matrix and packaging checks occur at
final validation. Release requires all 18 requirements verified and packaging
checks completed; weighted percentage alone is never permission to ship.
The 2026-11-18 UAT build has scoped unit, component, packaging and synthetic GUI
evidence linked from the acceptance matrix and requirement register. That
evidence does not close the full privacy, minimum-OS, Intel, IME or Gatekeeper
acceptance gates.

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
links, privacy-path patterns, usage exports and diagram label integrity. None of
these commands alone establishes packaged GUI, privacy or OS compatibility.

The package script assembles `ForgetfulChat.app` with bundle identifier
`fm.sergey.ForgetfulChat`, version metadata, icon and minimum OS, then ad-hoc
signs and packages the host architecture. Audio version `0.2.0` has full core,
live synthetic provider and scoped packaged GUI/privacy evidence. It is a local
ad-hoc package, not a notarized public distribution. The app is not sandboxed.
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

Package from the script's explicit allowlist; never ZIP the project root.
Inspect archive members and permissions, verify payload hashes and signature,
extract in a fresh directory, and launch the extracted app during release
acceptance. `release/<version>/` is generated output, not source documentation.
Follow Apple's current Privacy & Security “Open Anyway” guidance for a trusted
unnotarized app; do not recommend disabling Gatekeeper globally. The root
`docs/release/RELEASE_NOTES.md` is a UAT changelog, not proof of a published release.

## 12. Decisions and authorization

| ID | Decision | Source / status |
|---|---|---|
| D1 | Configurable OpenAI-compatible providers, advanced auth/headers/paths/model/parameter settings | Original user choice; advanced configuration reaffirmed in review item 9 |
| D2 | Grey separate thoughts with provider/model-specific field and marker profiles | Original user choice; configuration authorized in review item 8 |
| D3 | One global image provider, shared advanced transport/auth editor | Original user choice; corrections authorized |
| D4 | Companion model-file cards and explicit file/picture saves | Original choice and review item 1 |
| D5 | RAM-only sessions; settings persist; no app-controlled content traces after close except explicit saves | Original choice and review items 1–3; platform boundary in §9 |
| D6 | Sidebar conversation arrangement, native SwiftUI/SPM, Apple-only runtime, macOS 14+, arm64 initial artifact, ad-hoc signing, v0.1.0 | Builder defaults retained within user-authorized corrections; platform/distribution checks still required |
| D7 | Approval was given in initial task description | User reaffirmation in review follow-up, 2026-10-30; original timestamp/revision not reconstructed |
| D8 | Correct all reviewed gaps, README and builder workflow; credit Codex and GPT-6.1 Sol for spec preparation | Explicit review follow-up, 2026-10-30; current work is documents/agent support, not app implementation |

### 2026-11-14 UAT amendments

The user explicitly requested completing a UAT release and the following changes.
These amendments extend the original approved behavior without replacing its audit
or changing canonical requirement IDs/titles/weights.

| ID | Authorized change | Source |
|---|---|---|
| D9 | Working Add Provider; selectable provider list with details; unified chat/image addition; no separate Image settings section | User UAT feedback, 2026-11-14 |
| D10 | Include credential-free loopback Local Qwen and Local Image Generation presets; preserve saved settings | User UAT release request, 2026-11-14 |
| D11 | Conversational description followed by explicit image-generation request displays the generated picture in the same chat | User butterfly use case, 2026-11-14 |
| D12 | Native Stable Diffusion image API adapter for the configured local image service, retaining bounded RAM output and explicit-save boundaries | Necessary implementation of D10; machine information confirmed by local readiness checks |
| D13 | Remove the editable allowed-size list; use a provider-default or `WIDTHxHEIGHT` default, per-model dimension increment and maximum, and optional per-chat-action size override | User request, 2026-11-20 |
| D14 | Add independently selectable/configurable TTS and STT providers, per-block speech, Dictate and Voice Mode under the RAM-only audio contract; test and package the authorized change with planned version `0.2.0` | User-authorized audio scope and release request, 2026-11-21 |
| D15 | Refine audio/chat interactions: one answer-level speaker plus exact selected-text speech and whole-answer context actions; compact Dictate/Voice Mode icons; per-chat session-only “Speak thoughts” defaulting off; Voice Mode FIFO admission during generation with bounded sentence/paragraph speech chunks and capture paused only for playback; sticky manual scroll pause and reliable Jump to Latest | User-authorized correction, 2026-11-22 |

The UAT artifact is a prerelease for user acceptance testing, not a claim that all
final production acceptance cases have passed. Packaging restores the already
approved `fm.sergey.ForgetfulChat` bundle identifier from §11.

No additional approval request is required for the corrections authorized in
this turn. Keep the ledger hash synchronized through its authorized-amendment
path; do not fabricate a short approval reply or edit its database directly.
Future unrelated scope expansion still needs user direction.

## 13. Remaining implementation and release gates

The native Markdown renderer, streaming transport, settings UI, attachment flow,
image actions, explicit saves and UAT package are implemented. The current
acceptance record includes focused tests, synthetic GUI checks, release builds
and package integrity checks. Full requirement verification remains open. In
particular, release still needs the complete UI matrix, full privacy observation
(including force quit and save/cancel cases), IME behavior on the actual app,
macOS 14 runtime validation, Intel validation if claimed, and a real quarantined
download launch. See the latest status in [PROGRESS.md](../development/PROGRESS.md),
[RESUME.md](../development/RESUME.md), and the dated reports in
[development evidence](../development/evidence/).

Everything below this section is a dated authorization/amendment history. It
records why the current behavior was authorized; it is not a second, competing
current behavior specification. Sections 1–11 and the linked current contracts
are authoritative when a dated historical note describes an older interface.

Technical sources consulted 2026-10-30:
- [Chat streaming choice/delta/finish_reason](https://developers.openai.com/api/reference/resources/chat/subresources/completions/streaming-events)
- [Models list envelope](https://developers.openai.com/api/reference/resources/models/methods/list)
- [Apple ephemeral URL sessions](https://developer.apple.com/documentation/foundation/urlsessionconfiguration/ephemeral)
- [Apple unnotarized app launch](https://support.apple.com/en-us/102445)
- [SwiftUI Text and inline attributed text](https://developer.apple.com/documentation/swiftui/text)

Forensics/privacy limits are explicit engineering boundaries, not a claim that
an Apple API guarantees whole-system erasure. Retain evidence for the tested
OS/toolchain at release and revalidate external API contracts when they change.

### 2026-11-14 provider startup correction

User UAT feedback authorizes making bundled providers visible with existing saved
settings and available in New Chat, identifying Stable Diffusion in the shared
provider list, and replacing the local-only add button with Add Provider.
This corrects D9/D10 startup behavior while preserving explicit Save boundaries.

### 2026-11-14 chat usability and explicit exports amendment

User UAT feedback authorizes: grey thoughts visible by default with a persisted
Hide thoughts by default preference; compact layout and steady long-stream
following; named provider fields; explicit image continuation (including
“generate this image”); reply Copy/Regenerate/Generate Image actions; precise
selected-text menus; inherited provider/model settings for new chats; multiple
image-provider profiles and per-chat selection; sidebar icon selects and name/context
menus rename/delete; removal of Reset Chat menu, composer help and standalone
Generate Image/Save Image buttons; explicit complete offline HTML chat export.

Exports are a user-authorized extension of explicit saves, replacing the prior
exclusion of chat export. No automatic history or import is introduced. Full HTML
contains all retained turns, thoughts, notices, attachments and embedded images,
with escaped text and no scripts or external fetching. Explicit export and text
Save use native destination panels; cancellation writes nothing. All suggested
export filenames use sanitized chatname_YYMMDDHHmmSS plus the file extension.
Transcript selected-text menus contain only Copy, Share, Save as Text File,
Generate Image, Search with Google. Composer adds Cut and Paste. Share/search
are explicit OS/external actions and remain outside app-controlled retention.
Image context menus expose Save Image; no automatic save occurs.

Implementation and validation are tracked separately in the active checkpoint;
this amendment records authorization, not completion.

### 2026-11-14 provider controls and chat polish correction

User feedback supersedes the earlier name-click menu: both sidebar icon and name
now select the chat; right-click offers Rename/Delete. Thought edge whitespace
and disclosure spacing are reduced; content stays unchanged in RAM/export.
Image prompt turns identify their image-model destination. Supported image seed
fields are refreshed for each explicit image generation/test/retry/regeneration,
while other captured inputs stay fixed; unsupported APIs receive no new field.
Provider previews/tests validate and target the selected draft profile, report
progress/results visibly, and do not require a prior Preview click. An unrelated
invalid profile may block settings Save but cannot silently block a selected
valid provider test. Recovery still blocks network tests. System prompt editing
is multiline and visibly tall. The composer is white with dark text/caret.
The Allow non-loopback HTTP option is explained only, with no behavioral change.


### 2026-11-15 combined image request and presentation correction

User authorizes explicit compound requests such as “generate one prompt for an
ant drinking caffe, generate image”: the selected LLM first produces one image
prompt, then one image request starts from that completed answer only. A short
per-request instruction may constrain the LLM output. The pending destination is
captured at Send; thoughts and attachments are excluded from the image request.
Stop, failure, truncation, deletion or session end cancels the pending follow-up;
stale callbacks cannot trigger it. Ordinary prompt-writing requests do not trigger
images. A new draft written during the operation is preserved.

Leading/trailing presentation whitespace may be removed from thought/answer
displays while stored/exported text stays exact. Clicking a generated image opens
a RAM-only view fitted to the screen; clicking the large image or Escape closes
it. No temporary image files or external viewer are introduced.

The user removes the non-loopback HTTP opt-in. Configured HTTP and HTTPS API URLs
are accepted directly; legacy flags are ignored on load and omitted on future
Save. Normal URL/auth validation, TLS certificate verification and rejection of
HTTPS-to-HTTP asset downgrades remain in effect. This supersedes the earlier
HTTP acknowledgement requirement without changing the approved baseline audit.


### 2026-11-15 defaults, visible prompts and contextual image batches

User authorizes one persisted default chat provider and one default image provider.
Selecting a default clears the prior choice of that type; the initial/migrated
fallbacks are Local Qwen and Stable Diffusion. New chats still inherit available
previous selections; defaults apply when there is no previous choice. Missing
legacy fields load without rewriting settings; explicit saved choices survive.

Expose editable Global system prompt and Image prompt instructions in Settings.
The global text accompanies all LLM requests; provider/chat system instructions
retain their existing precedence, and visible image instructions are appended
only for image-prompt preparation. Empty text is respected. No hidden task system
instruction remains in orchestration. Save/Cancel boundaries apply to all fields.

Explicit requests for images based on the story prepare one concise prompt from
the latest completed story answer and its originating user request (preserving
the story subject). Requests based on the chat prepare one prompt
from eligible text in that chat. Thoughts, attachments, incomplete answers and
image turns are excluded. One to eight requested images run serially with the
same captured prompt/destination/parameters and fresh distinct supported seeds.
Only the first image adds the image-prompt turn; later results are separate image
replies. Stop/error/deletion/quit drops remaining requests and keeps completed
images. Unsupported/overflow counts fail locally with the draft preserved.
Existing single-image and explicit compound prompt requests continue to work.

Image memory admission reserves bounded response/source/conversion buffers and
pixel capacity appropriate to the configured resolution and remaining session
capacity. Decode rejects larger outputs before pixel materialization; the global
image and 256 MiB session limits stay intact. This permits serial small images
with prior retained results instead of reserving the largest possible image.


### 2026-11-15 implicit image follow-up correction

User feedback authorizes bare explicit image follow-ups such as “make 3 images”
after a story. A subjectless image command uses the latest completed text answer
and its originating user request to prepare one image prompt, then the existing
bounded serial batch runs with distinct supported seeds. “based on the story” is
not required. No prior answer produces a local actionable error with draft kept.
Counts retain the 1–8 limit; quoted, negated and prompt-writing discussion is not
routed to image generation. Explicit story/chat and direct-subject behavior remains.


### 2026-11-15 scene plans, queued submissions and layout preference

User raises image batches to 1–16. Counted direct subjects prepare a prompt without
requiring preceding chat. Story-linked requests include the original subject and
requested scene modifiers. Shared scenes reuse one prompt with distinct seeds;
different scenes prepare an exact-count bounded JSON string plan and use separate
prompts. The Different-scene image instructions are visible/editable in Settings.
Malformed/truncated/duplicate plans start no images; no silent fallback occurs.

Busy chat/image submissions enter a bounded RAM-only FIFO (32 pending across
the session), appear in the chat as Queued with Delete, and are never serialized
into an earlier request. Destination settings are captured at submission; context
is built when execution starts so queued story follow-ups can see the completed
story. A batch finishes before its chat's next job starts. Stop cancels current
work/remaining batch and queued jobs can resume after cancellation acknowledgement;
Delete removes only an unstarted job. Chat deletion/reset/quit discards its queue.
New drafts survive automatic dispatch. User messages name the LLM or image-model
destination. Queued data remains subject to aggregate memory accounting.

The transcript/composer divider is draggable and its bounded height is saved as
a settings-only preference on explicit drag completion, without requiring the
Settings Save button or persisting chat content. Unrelated settings drafts remain
untouched. This is a user-authorized exception to Save-button-only preferences.


### 2026-11-15 authorized universal image-action correction

User approves replacing natural-language phrase routing with native Chat
Completions generate_images tool calling and a selectable structured JSON
fallback. The selected LLM interprets the current request and eligible current-chat
context. It produces ordinary text/clarification or one bounded ordered batch of
self-contained prompts (1–16). Same-scene variants repeat a prompt; distinct
scenes use separate prompts with shared character/story details. Per-provider
Image actions selects Native tool calling, Structured JSON, or Disabled.
Behavioral instructions are openly editable in System Prompts. Only wire schema,
validation, bounded repair and dispatch are app code. /imagine and explicit image
context-menu/actions retain direct dispatch. Existing queue/provider snapshots,
fresh seeds, cancellation, privacy and memory limits continue to apply.
One schema repair may follow an invalid completed action; executed images and
transport failures are never automatically retried. There is no phrase grammar
in the production natural-language Send path. The approved baseline is preserved.

2026-11-17 validation correction within this authorized scope: image plans
explicitly declare same_scene or different_scenes. The app validates identical
prompts for shared scenes and unique prompts for different scenes. The visible
policy defaults plain counted requests to a shared representative scene; only
explicit variation/scenes request different prompts. No phrase router is added.


### 2026-11-17 authorized chat-control/limit correction

The user authorizes read-only block Copy with no selection, owning-message Delete,
provider/model context and generation controls with actual reported capacities,
current-chat enlarged-image navigation and exact previous-image repeats for
“one more”. Selection/composer actions retain their existing boundaries.
Deleting active input/results invalidates work before removal. Viewer navigation
is bounded with no wrap, click/Escape closes, and gallery state is RAM-only.

Context budget resolves model override → provider override → reported capacity,
capped by a reported capacity, reserves resolved output tokens, and conservatively
omits oldest complete exchanges from requests without deleting the transcript.
Required instructions/latest input remain or fail locally. Limits metadata comes
from explicit discovery; unknown values remain unknown. Existing saved limits
are preserved; new Qwen profiles choose16384 output tokens as an app default.
A provider length terminal remains completed with partial output and an actionable
warning. Temperature/top-p/seed/stop and transport timeouts remain configurable.

Native/structured generate_images adds repeat_previous with images:[] and count
(default1,1–16). Source is an exact completed-image prompt captured at task
execution and reused on explicit replay, with a fresh seed each time. The visible
system policy interprets the follow-up; no phrase router is added. Approval audit,
canonical definitions/weights and prior operator-only acceptance remain intact.


### 2026-11-17 user-authorized Z-Image Turbo provider

Add a credential-free OpenAI-compatible loopback image preset for
`http://127.0.0.1:8420/v1`, model `z-image-turbo`, size `512x512`, and
`steps: 9`. Make it the default for fresh settings and settings without an
explicit image-provider choice; keep existing explicit choices intact. The
Settings Add Provider menu exposes the preset and selects it as the image
default when chosen. The provider remains subject to the local service's own
availability and generation limits. This amendment does not alter the approved
requirements table or its approval audit.

### 2026-11-17 user-authorized input and provider controls

Unmodified Up/Down in the empty composer recalls this chat's previous user
prompts; Down past the latest prompt returns to empty input. Editing recalled
text exits recall mode; IME and modified arrow handling stay native. The enlarged
image viewer offers Save Image through the existing explicit save coordinator.
Settings exposes separate Add LLM Provider and Add Image Provider buttons; each
type uses one standard editor. Image profiles expose headers and all deadlines,
with unsupported SD fields visible but disabled. Provider row menus offer Delete
Provider and Make a Copy; copies receive fresh identities and the first unused
`_copy1`, `_copy2` suffix within their type. Copies retain configured fields and
do not take over the original default. Reset Settings and its store action are
removed; corrupt settings require external repair.

### 2026-11-17 user-authorized input/fullscreen follow-up

Home/End move to the start/end of the composer text (Shift extends selection).
Up starts prompt recall from any draft; Down past the latest restores the draft
captured before recall. The Local Presets menu is removed. Fullscreen Save uses
a sheet on the viewer so the displayed image stays in place. Completed images
refresh the open gallery for the same chat without moving the selected index;
Right can browse each newly available image. During Settings editing, layout
changes join the draft and do not write until explicit Save. Cancel discards them.

### 2026-11-17 user-authorized new-chat focus and optional prompt history

A new empty chat focuses its composer when the native editor attaches to the
active window. Appearance & Behavior includes “Use Up/Down arrows for prompt
history”; enabled by default for legacy compatibility. Disabled arrows retain
native input navigation. The setting is draft-only until Save; Cancel discards
it. Home/End behavior is independent of this preference.

### 2026-11-18 user-authorized settings and file attachments

Save is disabled when the settings draft equals committed settings. Model chat
capability editing and unknown badges are hidden; known non-chat exclusions and
transport validation remain internal. Finder file URLs dropped over the native
composer enter the existing attachment flow without changing its text. Images
retain the existing bounded multimodal transformation. PDF attachments (20 MiB,
100 pages maximum) extract selectable text locally into the existing bounded
512 KiB text payload with truncation notice; invalid, locked and textless scans
are rejected explicitly. No OCR or persistent provider file upload is added.

### 2026-11-18 user-authorized provider-decided capabilities

Treat every configured model as eligible regardless of capability metadata,
including saved unsupported flags and explicit model overrides. Defaults honor
the selected model, falling back to the first configured model. Model lists
retain configured order. Discovery and deleted-provider replacement use the same
policy. Image-bearing chat requests are serialized without a vision gate; the
provider returns an error if its model cannot accept them. Keep model identity,
request-size, transport, timeout and token-budget validation. Capability fields
remain decodable for existing settings but do not gate admission.

### 2026-11-18 user-authorized row controls, memory and status

Chat/provider lists expose small rename/delete icons and no context menus. The
saved Confirm before deleting chats and providers option defaults true and gates
both lists' removal warnings; false removes without a warning. Provider removal
is still staged until Save and authorizes disconnection of its referenced chats.
Copy remains available in provider details. Session memory limit is saved as
64–16384 MiB (legacy256). The allowance applies to retained payload plus active
reservations. A lower limit never discards content or revokes reservations;
cleanup remains allowed and new growth is rejected until usage fits.

A single-line icon/value status strip appears below input. Hover help names
request state, monotonic elapsed seconds (six decimal places,20Hz display),
context estimate when a window is known, configured output limit, measured
streamed characters/sec, per-chat queued count and actual macOS physical app
memory footprint sampled once per second. Unavailable statistics are omitted.
Elapsed time freezes at terminal/Stop and resets per admitted attempt, including
its captured submission delay. Context uses the existing conservative UTF-8 byte
budget proxy, not exact token counts. Token/sec is not fabricated. Status metadata
is RAM-only, per chat, ignores stale callbacks and is cleared on chat/session end.

### 2026-11-18 user-authorized status hover and throughput correction

Status help appears immediately on pointer hover in a bubble above the status
line. Its state lives outside timer-driven rendering so value refreshes do not
reset native tooltip delays. Speed is now explicitly approximate tok/s, derived
from streamed character count divided by four and output duration, including
thoughts. The approximation is labelled and explained; it is not a provider or
model-tokenizer count and can vary substantially by language/code/model. Output
limit follows Speed, with all other status ordering retained.

The final hover implementation uses an AppKit tracking area per indicator with
active-always entry/exit handling, rather than SwiftUI label help. Tracking areas
survive timer updates; clicking an indicator also reveals its explanation.

### 2026-11-18 user-authorized output controls and vector sources

Appearance & Behavior includes Characters per estimated token (0.1–100), saved
only on Save. The default30/7 maps a previous22.5tok/s estimate at4characters/token
to21tok/s. Status tooltips use short descriptions. Finished text throughput is
marked avg and remains the previous output's average until a new attempt starts.
Tables allocate compact per-column widths from the actual viewport, preserve
numeric minima and wrap text; scrolling remains when minimum widths cannot fit.

Explicit vector/SVG creation requests stay on the LLM, including /imagine vector
requests, with an SVG-source instruction and no raster tool/template. Regular
vector discussions do not invoke this creation rule. Original provider provenance
is retained for Retry. Every code fence has Save beside Copy, using exact UTF-8
source and a safe language-derived extension (unknown labels fall back to.txt).
SVG source detection also works for XML/unlabelled blocks; Save uses existing
chat-title/timestamp filename conventions plus.svg. No SVG execution or preview
is introduced. Clear Chat appears before Export Chat, deletes the old conversation
and opens a fresh automatically named empty chat, using saved delete confirmation.

### 2026-11-19 user-authorized sidebar, status-row and naming correction

Move the ForgetfulChat identity into a fixed header above the sidebar chat list
and remove the redundant upper-right New Chat control; the sidebar New Chat row
and Cmd+N command remain. Use independent sidebar row actions so selecting or
renaming a chat does not hide Rename/Delete controls or turn title selection into
editing. Committing the current title still marks it as manual without forcing a
sidebar rebuild. Place status indicators on the composer action line with Stop
and Send; when space is limited, the status viewport scrolls while the actions
remain available. Generated chat names use up to five whole words and 36
characters, with an ellipsis when the prompt is shortened. This is an authorized
correction to the existing multi-chat and composer workflows; the approved
requirement definitions and their identifiers remain unchanged.


### 2026-11-19 user-authorized compact empty chat and sidebar correction

Keep the transcript area compact until the first message arrives, while retaining
the full scrollable transcript for chats with messages. When a blank chat rename
is submitted, retain the prior title, leave edit mode and restore the Open, Rename
and Delete row actions. Align the sidebar New Chat row with the chat item icon
column. These are authorized corrections to the existing empty-chat and sidebar
workflows; the approved requirement definitions and identifiers remain unchanged.


### 2026-11-19 user-authorized chat interface correction

Keep the composer at the bottom of the chat pane and keep the transcript as the
flexible region above it, including before the first message. Make the transcript
start prompt visible in that flexible region without showing a scroll indicator
until the transcript has messages. Give the separator a usable drag target so it
adjusts the composer height. Hide the unused window toolbar row to reduce the gap
above the chat header, and render Clear Chat/Export Chat as small icon buttons
with accessible labels and help text. This corrects the prior compact empty-state
positioning while preserving the approved chat workflow and requirement definitions.

### 2026-11-20 user-authorized focus and divider clarification

Do not show a blue focus effect on the sidebar New Chat action when the app opens,
while keeping the action keyboard-operable. Render the transcript/composer divider
with the neutral system separator and native vertical-resize cursor/drag behavior.
Clarify that completed average tok/s is estimated for the current response, not an
average across the chat. These are scoped interface corrections; existing requirement
definitions and identifiers remain unchanged.

### 2026-11-21 user-authorized audio scope amendment

Add one audio provider collection distinguished by TTS/STT kind, with separate
editable profile selectors and persisted defaults. Profiles support endpoint
path, auth, headers and model; TTS adds voice, speed and the configured response
format, and STT adds language. Older settings with no audio keys load without a
destructive rewrite; an unset default resolves to the first matching-kind
profile, never a provider of the other kind.
Audio requests use the OpenAI-compatible speech shape: JSON request and binary
response for TTS, multipart transcription upload and JSON recognized-text
response for STT. This describes protocol compatibility only; exact engine
support is confirmed by focused acceptance and no engine/service is claimed
compatible based on another application's observation.

Add a Speak icon to every assistant output text block, Dictate that appends the
recognized utterance into its owning composer without sending, and Voice Mode
that transcribes one utterance, sends it through the selected chat provider,
speaks the completed answer and can listen again until visible Stop. Request
microphone permission only after explicit action. Do not record during playback.
All audio stays in bounded RAM: capture ends at 120 seconds or 16 MiB, whichever
comes first; transcription upload and TTS response cap at 16 MiB; TTS input and
recognized text cap at 64 KiB each. Reserve the operation's peak against the
session memory allowance and release buffers on completion, cancellation, chat
switch/deletion or quit. No audio is persisted. These additions leave the
approved requirement IDs, titles, weights, requirement definitions and §12
original approval audit intact; the new focused cases map to R-10, R-12 and
R-16. Version `0.2.0` is a plan, not a built or released artifact.

### 2026-11-22 user-authorized scroll and speech interaction correction

This follow-up refines the D14 audio interface. Replace per-output-block
speaker buttons with one accessible speaker action for each assistant answer
and exact speech of explicitly selected text. A selection context menu targets
exact selected text and includes Speak; a right-click without a selection
targets the full owning answer and offers Copy, Share, Save, Generate Image,
Search, Speak and Delete where available. Dictate and Voice Mode are compact
icon buttons with accessible labels/help; the “Speak thoughts” checkbox is
per-chat session state, defaults off, and is not a persisted setting.

Voice Mode submits each recognized utterance to the selected chat provider FIFO
while language-model turns may still be generating. It can capture during
generation, pause capture for each spoken chunk, and resume after playback.
Complete sentences/paragraphs plus a final remainder are read from message
parts in source order and spoken in bounded chunks; typed chat sends share the FIFO. Audio Stop ends audio work
without cancelling admitted chat requests. Audio Stop and chat Stop remain
separate actions.

Keep manual upward-scroll intent sticky across streamed text and asynchronous
Markdown layout. Jump to Latest explicitly resumes following; a downward gesture
resumes only at the measured bottom, not from proximity or overscroll. These
corrections preserve the original approval audit and canonical requirement
definitions; they are authorized for the 0.2.1 follow-up and not yet verified.


### 2026-11-24 user-authorized settings, speech and completion correction

The user authorizes direct Codex implementation without the Hermes coordinator
workflow. Explicit thought-region Speak reads the thought independently of the
per-chat Speak thoughts checkbox. Whole-answer/Voice Mode retain the checkbox.

Add a quiet 100 ms RAM-synthesized completion tone, enabled by default, with a
validated 1–86400 second threshold (default 60). A successful logical task, including
an image batch, sounds once when active duration reaches the threshold. Queue
waiting is excluded; stopped/failed/deleted/stale tasks stay silent. Current saved
sound settings apply at completion; OS output volume/device determines audibility.

LLM profiles share one editor and collapsed explanatory limit help regardless of
profile/model. Image Generation Providers has a separate list section. Preserve
configured profile differences and model overrides instead of silently copying
values between profiles. Decoder admission reserves available bounded pixel
capacity rather than limiting returned pixels to requested dimensions. Provider
rounding/upscaling is accepted within that reservation and the unchanged global
33,554,432-pixel and byte limits. Capacity errors give corrective actions.

Complete settings JSON can be explicitly exported, including credentials, as a
0600 file. Validated import replaces the full draft; Save persists atomically and
Cancel discards it. Bad imports preserve draft/committed state. Existing saved
settings load exactly, so deleted profiles do not resurrect. First-launch defaults
remain. The bundled ForgetfulChatConfig helper offers help/template/export/validate/
import using the same format, validation and repository; CLI import requires the
GUI to be closed. It makes no provider requests. Discovery and agent setup are
documented in [configuration.md](../configuration.md), also bundled as a resource.
The approved baseline, IDs, weights and approval audit remain unchanged.


### 2026-11-24 authorized 99-image and parallel audio/image correction

Raise the per-submission image batch maximum to 99, including native tool schema,
structured plans, repeats and repair instructions. Counts 0 and 100+ are rejected.
Serial execution, fresh seeds, Stop/deletion, per-asset caps and session accounting
remain. This is a batch-count maximum, not a promise that every resolution/count
fits the user's configured retained-memory allowance. Upgrade only the exact
previous built-in 16-image policy to the new built-in instructions when decoding
settings; preserve all customized prompt text and do not perform a startup write.

Correct overlapping reservations rather than raising the default session limit.
Image generation reserves its bounded byte-buffer peak without claiming all free
pixel capacity. Before ImageIO materializes pixels, read uncached source metadata,
validate the global cap and atomically reserve that actual pixel count. Returned
provider dimensions may still exceed requested dimensions. Release pixel scratch
after decode and byte-buffer reservations on every terminal/cancellation path.

During synthesis the audio controller reserves only the 16 MiB encoded-transfer
ceiling while AudioProviderClient owns its network scratch peak. After synthesis
returns and that client peak is released, atomically grow the existing audio lease
to the 96 MiB playback ceiling before decoding/playback. Failed growth leaves the
old token valid for cleanup. Stop/failure during capture admission must not install
a recorder after its generation has been invalidated. Preserve the 256 MiB default
and all existing caps; true exhaustion remains actionable, without automatic POST
replay, eviction or disk staging.


### 2026-11-24 authorized configurable image and speech controls

Add a global Maximum images per batch setting, validated1–99 and default99.
Each image-capable request includes the current numeric bound as authoritative
runtime metadata, superseding stale count claims in saved prompts and earlier
conversation. Known previous built-in numeric phrases are resolved for the request
without rewriting custom saved text. The same captured limit drives native schema,
plan validation and repair; later settings edits do not change active admission.
Request one ordered action for the entire set, including distinct prompts. Each
serial PendingImageBatch explicitly retains its original monotonic start, including
planning, across different prompt turns. One completion event covers the whole
batch; the short tone rewinds before each play and uses volume0.5.

TTS profiles add Sentences per speech request (1–8, default2). Group complete
sentences before another provider request to reduce repeated network gaps; byte
caps, paragraph flushes and adaptive playback splitting remain. Voice Mode emits
its first complete sentence immediately and groups subsequent sentences. This
changes request grouping, not provider-internal silence or a guaranteed latency.
No speculative synthesis requests, extra playback buffers or disk staging are added.

Explicit Discover Voices sends one bounded authenticated GET to the profile's
relative voice-list path (default audio/voices); it makes no synthesis request.
Accept a bare array or voices/data envelope of strings or objects with id, voice_id
or name. Response cap256 KiB, at most512 unique identifiers, each1–128 UTF-8 bytes
without controls; redirects rejected. Successful results update only the draft's
available choices and preserve the selected/manual voice, even if absent from
the list. Edits/navigation cancel or invalidate stale discovery; failure/unsupported
endpoint leaves prior choices and selection intact. Voice paths and grouping are
backward-compatible optional schema-v1 fields. Providers without a list endpoint
retain manual voice entry. Save/Cancel and settings-only persistence remain.


### 2026-11-24 authorized read-along speech and Settings independence

Explicit whole-reply Speak on a sending assistant message starts at that reply's
beginning, emits bounded TTS chunks, waits when caught up and resumes on appended
text until completion. It drains all final suffixes and flushes the remainder once.
It tracks only the exact chat/message and audio generation; Stop Audio, deleting
the owner, switching chat or ending the session invalidates it. Audio Stop does
not cancel the admitted chat request. Failed/stopped/retired generation does not
redirect speech to another message. Explicit selected-text Speak remains a fixed
selection. The first complete sentence is read early; later chunks use the saved
grouping. Thought inclusion retains the per-chat checkbox policy. Source pages
are capped at4096 UTF-8 bytes per part and preserve scalar boundaries; there is
no extra unbounded speech queue or disk staging. The source provider's captured
transport deadlines remain; no second arbitrary reader deadline is introduced.

Opening Settings preserves audio work and captured voice/speed/grouping. Settings
shows the audio phase (including microphone activity) and an explicit Stop Audio
control. Save/Cancel do not retarget in-flight speech. Actual chat navigation and
session-ending rules remain. TTS sentences per request is now a labelled numeric
field with existing1–8 validation. Speech speed has a persistent label/range and
explanation:1.0× is normal,1.01× is1% faster, lower values slower. Existing values,
including current voice and speed, are not automatically changed.


### 2026-11-24 authorized chat voice picker and short button help

When the effective selected TTS profile has saved discovered voices, the chat
composer shows a Voice picker beside Dictate and Voice Mode. Default preserves
its saved/manual voice even if absent from discovery. A discovered selection is
RAM-only per chat and provider, used by subsequent explicit speech and Voice Mode
starts. It never edits Settings or retargets active captured speech. Switching
providers preserves each provider's session choice; removed discovered choices
fall back to the saved voice. Deleting the chat/session clears choices. No voice
list triggers automatic discovery or preview. Without discovered voices the picker
is absent. Speech buttons expose short hover names matching their current action;
chat clear/export/send/stop/jump/attachment controls also have short help.


### 2026-11-25 authorized settings reset and reply speech controls

Settings has Clear Settings before Import/Export. Clear replaces only the draft
with empty-provider defaults, including removing saved audio/image profiles and
credentials from that draft. Import likewise replaces only the draft. Neither
writes settings, disconnects chats or retargets ongoing work until explicit Save;
Cancel restores committed values. Export remains an explicit file save of the
visible draft. Clear/Import show a reminder that Save applies their results.

An explicit speaking reply exposes Pause/Resume and Stop underneath that exact
message, including synthesis/source-wait phases. Pause retains decoder position,
gates later playback and suspends the native wall-clock watchdog; Resume rearms
it from remaining audio duration. Stop invalidates the generation and releases
current/prepared audio. Settings navigation preserves paused state. Deleted
messages/session end clear it. Message Delete uses a trash icon with accessible
name and hover help; reply actions have descriptive short help.

Explicit whole-answer/selected/live-follow speech prepares one bounded encoded
chunk ahead during current playback. It never decodes two chunks concurrently.
Playback ceiling admission precedes lookahead to avoid crowding out the first
chunk; encoded leases remain held until transfer or discard. Low-memory admission
before transport retries once after current playback releases its lease, falling
back to serial behavior without raising limits. Provider/network failures are
not blindly retried. Adaptive oversized-response splitting remains bounded.
Thought preference is checked both before synthesis and playback. Stop joins the
owned playback task, drains final chunks on normal completion, and preserves
request/profile/source ordering. Continuous Voice Mode retains its capture-safe
supervisor; this lookahead change applies to explicit transcript speech. No PCM
rewriting or provider-side silence trimming is introduced. Provider/model pauses
inside returned audio and synthesis slower than playback can still be audible.


### 2026-11-26 accepted local release and public documentation

User explicitly accepts `0.2.4-uat.20261125.1`, requests release with brief checks,
illustrated README/root user guide, available token accounting and publication
privacy/Git cleanup. Promote accepted behavior as local `0.2.4` without extensive
acceptance reruns. Historical full privacy, minimum-OS, Intel, microphone and
quarantine gates are not asserted passed. No remote upload requested. Earlier
approvals and canonical requirement definitions remain intact.


## 2026-11-28 — User-authorized speech and provider controls

The user requested Pause/Stop for reading and Voice Mode, a Voice Mode mute
button, longer configurable listening before generation, provider/model temperature
(default 1), unified thinking levels including Off where supported, a bottom-right
thinking dropdown whose selection becomes the saved default, complete icon-button
help, a new UAT and updated documentation. Existing user-guide screenshots must
remain; add a new item and screenshot of the changed area.

The user then explicitly instructed Codex to ignore QwenBuilder and first amend
project documentation so that QwenBuilder directives do not apply to work requested
of Codex. AGENTS.md and RESUME.md were updated and documentation validation passed.
The user subsequently instructed: “now do the tasks”. This authorizes direct Codex
implementation and local UAT preparation. No remote publication is implied.


## 2026-11-28 — User-authorized UAT control polish

After testing UAT1, the user requested removal of the visible Thinking label,
concrete model-native dropdown levels including Off, repair of missing/intermittent
hover bubbles, removal of the second Voice Mode stop and placement of Voice Mode's
buttons next to its own button. This authorizes the native-level/default mapping,
shared reliable hover tracking and contiguous single-stop layout. Preserve prior
UAT artifacts and existing guide screenshots; deliver an updated local UAT.

## 2026-11-29 — Read Replies and explicit model capabilities

User authorized a separate LLM-answer-only speech mode beside Dictate/Voice Mode,
starting the current reply when enabled during generation and honoring Speak
thoughts. Every model needs a temperature field, default 1. Thinking choices must
come from the model API where available or a manually editable add/remove list;
no unsupported catalogue. Settings disclosure text must open its section. This
supersedes the previous model-name heuristics while preserving the dated audit.
Requested UAT/documentation workflow remains in scope.

## 2026-12-02 — Normal release and shared Speak thoughts

User requests Speak thoughts saved across chats/app launches, normal release,
updated public docs/screenshots and an advertisement-style README screenshot
with arrows emphasizing sound, pictures and in-memory chats.


## 2026-12-05 follow-up authorization record

User rejects the dedicated theme row, requests a standard oval sliding-thumb
switch in the existing window header or beside Export Chat, and removes
Connection Test from provider settings. The current correction is specified in
SPEC's dated December 5 amendment. The earlier baseline remains unchanged above.


## 2026-12-05 provider selection and prompt-language authorization

User reports provider rows cannot open their settings and requests the defect
fixed. User also directs all English-enforcing system instructions to follow the
user's language, retaining English as a fallback rather than a requirement.
The current SPEC's dated correction records implementation scope; the historical
baseline and approval definitions above remain preserved.


## 2026-12-05 stable theme, model metadata and skill-test authorization

User directs the switch to remain beside Settings at all times, asks verification
and import of available model settings, and reauthorizes local-model testing,
especially Inkling. User additionally requests a setup skill usable by a less
capable agent, documented thinking-level research when discovery is insufficient,
and a Luna subagent test configuring this Mac from zero. The rehearsal is isolated
and preserves the real settings; prior approval definitions remain above.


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


### 2026-12-06 — Normal release and GitHub publication authorization

User requests explanation of Z-Image guidance, local-model testing, new real
screenshots, all documentation updates, a normal release and GitHub publication.
User confirms using the same existing upload script and GUI release-file workflow.
Live schema review exposes ignored OpenAI steps; adding explicit mfluxible native
compatibility makes the existing Steps control effective. Saved profiles remain
unchanged, with explicit upgrade guidance. Actual results and publication receipt
are in docs/development/evidence/release-20261206. Approved baseline definitions
and dated corrections above remain preserved.
