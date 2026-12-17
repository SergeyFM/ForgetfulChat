# 0.2.9 — 2026-12-17

- Star a default model, keep model selections when clearing a chat and open model settings from the chat.
- See sent photo dimensions, compare numbered recreations and copy or export generation prompts.
- Recall prompts from an empty composer and use End within a line.
- Clarify uncertain counts, keep SVG and descriptions out of recreation, and prevent regeneration from substituting an earlier attachment.
- Resize photos before base64 encoding. Restart interrupted vision analysis by reattaching the photo.
- One ZIP contains the Apple silicon app, MIT license, offline HTML README, provider configuration skill and sanitized settings example.

Targets macOS 14+. Ad-hoc signed and unnotarized. Testing on macOS 26.7.1 does not establish Intel, minimum-OS or Gatekeeper compatibility.

# 0.2.9-uat.20261216.5 — Composer and image prompts

Ordinary images and loop candidates show the exact generation prompt beneath
the picture in smaller, secondary text with a thin vertical rule. Select the
text or use **Copy generation prompt**. With history enabled, start with Up
in an empty composer. Up and Down browse until you edit the recalled text.
End moves to the end of the current line. Shift+End extends the selection.

# 0.2.9-uat.20261216.4 — Candidate prompts

Each numbered recreation shows the exact prompt sent to the image provider
beneath its picture. Select part of the text or use **Copy generation prompt**
to copy it all. Explicit HTML exports keep each prompt with its candidate.

# 0.2.9-uat.20261216.3 — Sent photos and similarity scores

Sent photos appear below your message. Click a preview to enlarge it. The
caption shows the filename. If the photo was resized, it also shows the original
and submitted pixel dimensions, for example `picture.png (1200x800 -> 768x512)`.
The preview uses the sanitized in-memory copy. Explicit HTML exports include
the caption.

Each reviewed candidate keeps its numeric similarity score in this chat.
The final reply includes the top three numbers and scores. You can ask which
images scored highest later. The latest run's scores enter normal chat context
without resending its photos. Context trimming and message deletion can
remove results.

# 0.2.9-uat.20261216.2 — vision-guided recreation

### Recreate an attached photo

Choose a chat model that can compare two photos and an image provider. Attach
one photo and press **Send** with a request like “Recreate this image, 40 turns”
or “Generate images in a loop as close as possible to the attached photo.
Pay special attention to the tail. 50 turns.” For an unclear recreation
request, answer the question in chat with “once” or a count such as “40 turns”.

The selected chat provider receives the original for analysis, then the
original and each numbered candidate for review. The image provider receives
generated prompts. The app asks the vision model to weight your emphasized
detail as half the score, correct the prompt and compare again. The final
reply lists up to three highest-scoring image numbers. Scores are subjective.
The model can miss details and later attempts can be worse.

A 50-turn run uses 50 generations and 51 vision requests, plus at most one
retry per malformed review. Provider charges and session memory limits apply.
Use **Stop** to interrupt. The configured image batch limit caps the count
at up to 99. Direct English recreation requests are recognized locally.

# 0.2.9-uat.20261216.1 — local Apple silicon candidate

## Model and image controls in the local 0.2.9 UAT

In Settings → Providers, star a model and save. Its provider and model become
the startup default. New Chat still inherits a valid current selection. Clear
Chat keeps the chat and image model choices. The gear beside the wider model
menu opens that model's settings.

For vision chat, large uploads are resized in memory for sending. The longest
side starts at 768 pixels and may drop to 96 to fit the context after reserving
configured output tokens. Text, framing and visual patch counts are estimates.
A provider can use a different tokenizer or reject an image.

For **Match image**, attach exactly one picture, describe the subject in the
composer and click **Match image** instead of Send. The selected image provider
receives your description and subsequent color instructions. The reference
stays in the draft and ordinary Send will include it. ForgetfulChat compares
16×16 RGB grids locally and reports the closest attempt so far. The score
measures color and rough layout, not semantic or facial similarity. Stop ends
the search. It also ends on an identical grid or after five attempts, subject
to the lower image batch limit. Each generation may incur provider charges.

# 0.2.8 — 2026-12-06

- Saved native light/dark switch always beside Settings, without an extra header row.
- Curated model list with gear/remove; Fetch shows the complete selected/unselected catalog and retains available metadata.
- Provider rows open their editors reliably; built-in prompts follow the user's language with English fallback.
- Chat menus identify provider and model; audio voices follow the selected model and endpoint.
- Conditional Guidance/Steps in chat and Settings; Return saves chat defaults for future requests.
- Stable input/output divider with no moving-coordinate feedback.
- Native mfluxible image API, making Z-Image steps effective rather than silently ignored by its OpenAI route. Turbo guidance stays hidden.
- Offline illustrated HTML README, portable provider-configuration skill and sanitized settings example in every release ZIP.
- New screenshots from actual local Inkling, Z-Image Turbo and Stable Diffusion runs.

## Existing Z-Image profiles

Saved profiles are preserved. For mfluxible0.9.3, select **mfluxible native**, use
the server root (without /v1), and path `mfluxible/v1/images/generations`. Re-enable
Steps with9 for the checked Turbo model. Omit guidance: health reports no support
and the native API rejects it. The separate OpenAI route ignores steps. Research
other model/server versions rather than assuming these values are universal.

## Distribution and validation

Apple silicon (arm64), macOS14+ target. Ad-hoc signed; not notarized. The checked
host is macOS26.7.1(25G241). Full545 offline tests/78 isolated runs pass, with
focused native/memory checks, actual6-model chat and2-model TTS/Whisper checks,
real native GUI/image generation, and fresh screenshots. Exact package integrity,
publication state and limits are in the
[release report](../development/evidence/release-20261206/report.md). Physical
microphone, minimumOS runtime, Intel, quarantine and broad privacy acceptance
remain separate. App-controlled conversation/audio storage is RAM-only; settings,
explicit saves, macOS and provider-side retention have their own boundaries.

---

# 2026-12-05 — Stable theme location and imported model metadata

The switch stays beside Settings on every screen. Fetch/Add displays and retains
available context/output limits, explicit thinking metadata, capabilities,
supported parameter names and temperature/Top P defaults. Sampling defaults are
applied only by an explicit action; existing preferences remain intact.

The setup skill includes complete speech schemas, research steps when thinking
levels are missing, roundtrip validation and reasoning-aware smoke tests. An
independent Luna setup rehearsal and actual local Inkling/Qwen checks are recorded
in the [validation report](../development/evidence/model-metadata-20261205/report.md).

# 2026-12-05 — Clickable provider profiles and user-language instructions

Fixed provider names that did not open their editor. All chat/image/TTS/STT rows
now select explicitly, with separate rename/delete controls and a visible
selection highlight. Built-in image instructions follow the user's language or
requested language; English is a fallback. Exact older defaults migrate on load,
while custom and empty prompts remain unchanged. No translation/detection call.

Local UAT validation: [correction report](../development/evidence/provider-language-20261205/report.md).

# 2026-12-05 — Native light/dark switch and simpler provider settings

Removed the added theme header row. A standard sliding-thumb switch sits beside
Export Chat and shares the existing Settings footer outside chats. Theme changes
still save immediately. Removed LLM Connection Test and its request preview;
Fetch Models remains explicit metadata discovery without inference.

Local UAT validation and limits: [correction report](../development/evidence/theme-correction-20261205/report.md).

# 2026-12-04 — Theme, curated models and offline setup documents

Next local UAT adds an always-visible upper-right light/dark button that saves
immediately, independent of pending Settings edits. Provider settings show compact
selected-model rows with gear/remove icons. Fetch Models opens a searchable
Add/Selected catalog without inference or replacing the curated list. Advanced
settings remain available in expandable sections. Save/Cancel still governs
provider/model changes.

New release archives require README.html with offline images/references,
provider-configuration-skill.md and a validated credential-free settings example.
Existing release artifacts are preserved. No server inference is used for this
follow-up; validation scope and remaining platform/privacy gates are recorded in
[the follow-up report](../development/evidence/settings-20261204/report.md).

# 0.2.7-uat.20261204.1 — Inkling streaming verification

- Local UAT checkpoint for the Inkling 2 Mini investigation; app runtime behavior is unchanged.
- Added regression coverage for native reasoning separation, numeric streaming, history exclusion and prefill keepalives.
- Earlier live observations found that Off/none and native effort0 still return reasoning; clean streams did not reproduce duplicated answers or analysis leakage.
- This UAT package is validated with offline tests and synthetic stub providers only. No local inference service is contacted during UAT validation.

Local arm64/macOS14+ target, ad-hoc signed UAT; no normal release publication or
notarization. Actual checks and existing privacy/platform limits are recorded in
`docs/development/evidence/inkling-20261204/report.md`.

# 0.2.6 — 2026-12-02

- Speak thoughts now persists across chats and launches; old settings default off.
- Includes Read Replies, Voice Mode, microphone mute, speech Pause/Resume/Stop,
  longer listening delay and per-model temperature/thinking controls from UAT.
- Updated public guide, fresh screenshots and annotated README feature artwork.

Native Apple silicon/macOS14+ target, ad-hoc signed. No notarization or remote
publication performed. Scoped checks and remaining platform/privacy limits are
recorded in `docs/development/evidence/release-20261202/report.md`.

# 0.2.6-uat.20261129.1 — Read Replies and editable model options

- Read Replies voices LLM answers while you type or Dictate; enabling during generation reads the current answer and respects Speak thoughts.
- Every model exposes Temperature directly, default 1 for unconfigured values.
- Thinking levels use optional API metadata or editable manual add/remove lists with native names and supported off; model-name guesses removed.
- Settings disclosure rows open when their text or row is clicked.
- Existing hover help and adjacent single-stop Voice Mode controls retained.

Local arm64/macOS14+ target, ad-hoc UAT; actual validation and limits are recorded
in the read-replies evidence. No remote publication or notarization.

# 0.2.5-uat.20261128.2 — Native levels and reliable hover help

- Hide the Thinking label and show the concrete selected native level, with no generic Default entry.
- Qwen3.8 uses off/low/medium/xhigh, default xhigh; Off disables thinking through its template switch.
- Preserve native names such as xhigh and retain each model's supported choices and saved defaults.
- Refresh-stable hover tracking and visible help for app controls, including disabled icons, without stealing focus or clicks.
- One Voice Mode stop, with Mute, Finish Utterance and Pause/Resume beside it before the voice picker.

Local arm64, macOS14+ target, ad-hoc UAT. Actual checks and remaining physical
microphone/provider/platform/privacy limits are recorded in the development evidence.
No remote publication or notarization.

# 0.2.5-uat.20261128.1 — Speech and thinking controls

- Chat and Settings Pause/Resume/Stop for reading and Voice Mode; reply controls follow Voice Mode playback too.
- Separate Voice Mode microphone Mute/Unmute; muted input is discarded while admitted replies continue.
- STT silence delay 0.5–10 seconds, default 2 seconds, replacing 0.9 seconds.
- Provider/model temperature controls, default 1, with inherited model overrides.
- Shared thinking settings with supported effort or Off/On choices and provider wire adapters.
- Bottom-right thinking picker saves the choice as the provider/model default.
- Missing icon help restored; guide adds a new screenshot while preserving existing images.

Local Apple silicon UAT, macOS 14+ target, ad-hoc signed and not notarized.
Actual checks and remaining limits are in the development evidence; historical
full privacy/UI/IME, physical microphone/real-provider listening, minimum OS,
Intel and quarantine gates are not newly claimed. Nothing is uploaded.

# 0.2.4 — Accepted release, 2026-11-26

Promotes the user-tested and accepted `0.2.4-uat.20261125.1` behavior to
`0.2.4`. No application behavior changes are introduced in this release.

- Reply speech supports Pause, Resume and Stop with bounded one-chunk lookahead.
- Clear Settings and Import remain drafts until Save; Cancel restores saved settings.
- Independent chat, image, text-to-speech and speech-to-text profiles.
- Updated README, illustrated user guide, usage accounting and publication audit.

Distribution: native Apple silicon, macOS 14+ target, ad-hoc signed and not
notarized. User acceptance is recorded separately from historical full privacy,
IME, physical microphone, macOS 14, Intel and quarantined-download gates; those
checks are not claimed as passed. Nothing is uploaded automatically.

# 0.2.4-uat.20261125.1 — Reply speech controls and settings reset

- Clear Settings before Import/Export; Clear and Import apply only on Save, with a visible reminder.
- Reply-local Pause/Resume and Stop, trash icons and descriptive action tooltips.
- One bounded TTS chunk prepared during playback reduces request gaps, with serial fallback at low memory.

# 0.2.3-uat.20261124.3 — Chat voice selection

- Discovered TTS voices appear beside the chat speech buttons; selections are local to the chat and preserve Settings/current playback.
- Short button hover names for speech and chat actions.

# 0.2.3-uat.20261124.2 — Live Speak and background audio

- Whole-reply Speak follows a generating answer from its beginning, waits for
  slow output and reads the final remainder. Selected text remains exact.
- Speech continues while Settings is open, with phase and Stop Audio controls.
- Sentences per request is a direct labelled number field. The speed field is
  explicitly labelled and explains1.01× as1% faster than normal.
- Existing voice, speed and numeric validation are preserved.

Local ad-hoc candidate; previous public-release/privacy/platform/microphone gates
remain open. No personal settings were changed.

# 0.2.3-uat.20261124.1 — Image batch and speech controls

- Configurable image maximum (1–99, default99), authoritative in every model
  request, schema and captured validator, overriding stale16-image instructions.
- Explicit batch start retained across distinct prompts; completion tone rewinds
  on every play and remains a short100 ms tone.
- TTS sentences per request (1–8, default2) reduces repeated sentence-request gaps;
  Voice Mode still speaks its first complete sentence early.
- Explicit bounded voice discovery and selection with a configurable GET path;
  current/manual voice stays selected. Save/Cancel applies to new options.

Local ad-hoc candidate. Voice listing depends on provider support; manual entry
remains. Previous full privacy/platform/microphone/quarantine/notarization gates
remain open. No private settings were changed.

# 0.2.2-uat.20261124.2 — Parallel audio/images and 99-image batches

- Raise image batches to 99; retain serial execution and configured memory limits.
- Fix image reservations monopolizing capacity needed by audio. Actual returned
  pixel memory is reserved just before decode, allowing provider upscaling safely.
- Stage encoded speech and playback leases separately instead of overlapping
  maximum playback and network scratch reservations.
- Guard capture admission against Stop/failure so a late recorder cannot retain
  memory after its generation was invalidated.
- Upgrade the exact previous built-in image policy to 99; custom prompts remain.

Locally testable ad-hoc candidate; prior public-release/privacy/platform gates
remain open. The CLI and agent guide remain at their previously documented paths.

# 0.2.2-uat.20261124.1 — Settings and task feedback

- Explicit Speak on thoughts ignores the Speak thoughts checkbox.
- Quiet 100 ms completion tone after successful tasks of at least 60 seconds,
  with a checkbox and configurable threshold in Appearance & Behavior.
- Image decoding accepts provider dimension rounding/upscaling within reserved
  memory and existing global caps; capacity errors give corrective actions.
- Shared LLM editor with compact limit help; separate Image Generation Providers.
- Complete settings JSON import/export; import replaces the draft, Save applies
  it, Cancel discards it. Saved profiles remain exact after restart.
- Bundled ForgetfulChatConfig help/template/export/validate/import commands and
  configuration guide for agents; same validation and atomic repository as GUI.

Development candidate; full privacy/platform/physical-microphone/quarantine and
notarization gates remain open. Exports include credentials; keep them private.

# 0.2.1 — Transcript and Voice Mode corrections

Streaming keeps completed Markdown blocks stable and removes display-only
trailing whitespace. Manual scroll-up pauses following; Jump to Latest and
bottom-follow use committed layout without competing animations or elastic
overscroll.

One speaker beside Copy reads the whole answer. Selected text has Speak;
unselected context actions target the complete answer. Click outside a selection
to clear it. Every request and answer has Delete. Dictate and Voice Mode use
compact icons, and Speak thoughts is a per-chat session-only checkbox, off by
default.

Voice Mode admits spoken and typed turns into the FIFO during generation and
starts speaking completed sentences before the reply finishes. Long speech is
split into bounded chunks, with bounded subdivision for oversized playback.
The microphone pauses during playback; silent preemption does not call STT.
Audio Stop leaves admitted chat work running.

Full core verification passes 474 tests in 69 isolated runs, including 14 audio
lifecycle/chunking checks. This is an arm64, ad-hoc-signed local package.
Physical microphone conversation, full privacy/UI/IME, macOS 14, Intel,
quarantined-download first launch and notarization remain separate open checks.

# 0.2.0 — Audio support

Adds independently configurable TTS/STT providers, output-block speech,
Dictate, and Voice Mode. Audio requests use OpenAI-compatible speech and
transcription endpoints; profile credentials remain private settings. Recorded
and generated audio stay in bounded RAM. Microphone access is requested only
after an explicit capture action, and capture pauses during playback.

Full core verification passes 463 tests in 68 isolated runs; 23 focused audio
checks pass. A live synthetic phrase roundtrip through the production TTS/STT
client passes. The packaged synthetic GUI verifies three output-block speakers,
playback Stop, canceled pending speech with no late playback, separate provider
controls, settings Add/Copy/Cancel and normal quit. The monitored temporary home
has no new files or content canary hits; the process filesystem trace is retained.

This is an arm64, ad-hoc-signed local package, not a notarized public distribution.
Real microphone capture/voice conversation, complete privacy/UI/IME, macOS 14,
Intel and quarantined-download first launch remain unverified. The synthetic
checks do not close those gates or promise OS/provider erasure.

# 0.1.0 — Initial release package

This is the first non-UAT versioned package of ForgetfulChat. It contains the
application verified by the 440-test core suite and release build. The current
privacy checks cover synthetic error echo, oversized downloads, streaming,
explicit saves, quit cleanup and clipboard ownership, but remain partial and do
not close the full privacy acceptance matrix.

This package is ad-hoc signed and not notarized. Developer ID signing, full
UI/IME and privacy acceptance, minimum macOS, Intel, and quarantined-download
first-launch checks remain open; this package is not a signed/notarized public
distribution.

# 0.1.0-uat.20261120.5 — image viewer stability

The enlarged-image viewer now resolves its display from an explicitly provided
screen, an active window, or the main display without force-unwrapping AppKit's
optional window/display state. If no display is available, it leaves the viewer
closed instead of crashing.

This remains an ad-hoc-signed UAT candidate. Notarization and full UI, privacy,
minimum-OS, Intel, IME and quarantined-download acceptance remain open.

# 0.1.0-uat.20261120.4 — Code cleanup and validation refresh

No product behavior changed from .20.3. Removed an unused thought-collapse
delay declaration and cleaned up unused test setup and Swift closure warnings.
Updated the synthetic GUI fixtures and Accessibility driver to match the current
provider defaults, composer, and generated-image controls.

This is an ad-hoc-signed UAT candidate. Full privacy, minimum-OS, Intel, IME,
quarantine and final release acceptance remain open.

# 0.1.0-uat.20261120.3 — Chat interface focus and status correction

The sidebar New Chat action no longer shows a blue focus effect on startup while
remaining in the keyboard-accessible sidebar. The transcript/composer divider
uses a neutral system separator, vertical-resize cursor and native drag handling.
The completed tok/s help identifies the average as estimated for the current
response rather than for the entire chat.

# 0.1.0-uat.20261120.2 — Per-request image resolution

Image provider settings now use a default `WIDTHxHEIGHT` or Provider default, a
width/height increment, and a maximum `WIDTHxHEIGHT`. Blank or zero default size
selects Provider default. The fixed Available image resolutions list is removed.
Chat image actions use the configured default unless the user explicitly asks
for dimensions; explicit dimensions are checked against the selected provider's
increment and maximum before dispatch.

# 0.1.0-uat.20261119.3 — Chat interface layout

The chat composer stays at the bottom of the chat pane; its separator now has a larger drag target and saves the selected height. The transcript expands above it before the first message, with a centered prompt and no empty-state scroll indicator. The unused window toolbar row is hidden to reduce top spacing. Clear Chat and Export Chat use compact icon-only buttons with accessible labels and hover help.

# 0.1.0-uat.20261119.2 — Compact empty chat and sidebar recovery

Empty chats now show a compact start prompt instead of an expanding blank transcript. A blank rename keeps the old chat title, exits editing, and restores its row controls. The sidebar New Chat row is aligned with the chat item icons.

# 0.1.0-uat.20261119.1 — Sidebar, status row and concise chat names

The app identity now sits above the sidebar chat list. The upper-right New Chat
control is removed; the sidebar New Chat button and Cmd+N remain. Sidebar chat
rows keep their Rename and Delete actions after a rename, including a same-name
commit, and selecting a title opens the chat. Generated chat names use up to
five whole words and 36 characters, adding an ellipsis for omitted text.

Request status now shares a line with Stop and Send. On narrow windows, the
status indicators scroll in the available space while the action buttons remain
visible. Earlier notes follow.

# 0.1.0-uat.20261118.8 — Output controls and vector-source saves

Added saved characters-per-token calibration (default30/7, mapping22.5 to21tok/s),
short status help and avg marker for completed throughput. Output tables shrink
columns to the viewport with wrapped text and readable numeric minima. Explicit
vector/SVG creation stays on the LLM with no raster generation tool. Code blocks
have Save beside Copy; SVG uses timestamped chat filenames and .svg. Clear Chat
appears before Export Chat and replaces the old chat with a new automatic name,
using the saved deletion confirmation preference. Earlier notes follow.

# 0.1.0-uat.20261118.6 — Status hover help and estimated tok/s

Status indicators now show immediate hover bubbles independent of timer refresh.
Generation speed is shown as approximate tok/s using streamed characters divided
by four per token and output duration; the tooltip explains the heuristic and
its language/model limitations. Output limit moves after Speed. Earlier notes follow.

# 0.1.0-uat.20261118.4 — Row controls, memory settings and status bar

Chat and provider rows have rename/delete icons without context menus. The saved
Confirm before deleting chats and providers preference controls warning dialogs.
Provider edits/removals still require Settings Save; Make a Copy remains in the
provider detail panel. Session memory limit is configurable from 64 to 16384 MiB
(default256); lowering it preserves existing content and blocks further growth.
A single-line status strip under the input shows available request state, frozen
six-decimal elapsed time, context estimate, output limit, streamed character speed,
waiting queue count and actual macOS app physical memory footprint. Hover help
explains each measure; the memory value is independent of the session allowance.
Earlier notes follow.

# 0.1.0-uat.20261118.2 — Provider-decided model capabilities

Configured models and image-bearing requests now proceed regardless of saved or
discovered capability flags. The receiving provider reports unsupported inputs.
Capability metadata no longer filters model lists, defaults, replacements or Send.
Normal provider/model identity, size and transport validation stays active.
Earlier notes follow.

# 0.1.0-uat.20261118.1 — Settings state and file attachments

Save is disabled when the Settings draft has no effective changes. Removed the
chat capability editor and unknown model badge. Native input file drops attach
files instead of inserting paths. Text is sent as message content; images use
multimodal image parts; PDFs now send locally extracted selectable text.
PDF limits: 20 MiB, 100 pages, 512 KiB extracted UTF-8; scanned/locked/invalid
PDFs report a rejection. No OCR or persistent provider uploads are introduced.
Earlier notes follow.

# 0.1.0-uat.20261117.8 — Input focus and optional history

New empty chats focus the input box. Appearance & Behavior now offers a saved
Up/Down prompt-history toggle; disabling it restores native cursor navigation.
The toggle follows Save/Cancel and defaults to enabled. Earlier notes follow.

# 0.1.0-uat.20261117.7 — Input and fullscreen follow-up

Home/End move the composer caret; prompt history restores the unfinished draft
when Down passes the newest prompt. Removed Local Presets. Fullscreen Save uses
a sheet attached to the viewer, and newly generated images extend the open
gallery without changing its position. Composer resizing during Settings edits
stays pending until Save. Earlier release notes follow.

# 0.1.0-uat.20261117.6 — Composer, viewer and provider controls

Added prompt recall with Up/Down and an empty composer after the newest entry.
Enlarged images now offer Save Image through their context menu. Settings has
separate Add LLM Provider and Add Image Provider buttons, standard fields per
provider type, image headers/deadlines, and row menus to delete or copy profiles
with numbered copy names. Reset Settings and its action were removed; recovery
requires external settings repair. The preceding release notes follow.

# 0.1.0-uat.20261117.5 — Z-Image Turbo provider

Added the credential-free Z-Image Turbo image preset at
`http://127.0.0.1:8420/v1`, with model `z-image-turbo`, `512x512` output and
9 steps. It is the default for new settings. Existing explicit image-provider
choices remain unchanged; Add Provider lets you add/select Z-Image Turbo and
mark it as the saved default.

Image generation is tested against the local service. This UAT build stays
ad-hoc-signed and is not notarized; production privacy, minimum-OS/Intel,
quarantine and IME acceptance gates remain open.

# 0.1.0-uat.20261117.4 — chat controls, token limits and image follow-ups

Right-click a chat text block to Copy it without selecting text, or Delete its
owning message. Selection Copy stays exact; the input menu is unchanged.
The enlarged image viewer offers Previous/Next buttons and Left/Right arrows
across the current chat, with no wraparound; click or Escape still closes it.

“one more” after image generation reuses the exact stored prompt with a fresh
seed. The selected model requests a bounded repeat action rather than rewriting
the prompt. Queued repeats resolve their source after preceding work completes.

Provider settings expose Context & Generation controls, model overrides, output
parameter selection, sampling and provider-reported capacities on Discover Models.
Context budgeting conservatively omits oldest complete exchanges without deleting
them from the chat. Generation-limit completion retains the partial story and
shows an actionable warning. New Local Qwen profiles use16,384 output tokens;
existing user limits remain unchanged and can be increased in Settings.

Local UAT candidate. Actual checks, privacy limits and measured usage are recorded
under docs/development/evidence/chat-controls-20261117/ and docs/usage/.

---

# 0.1.0-uat.20261117.3 — universal image tools

Natural-language image requests now use native generate_images tool calling,
with an explicit Structured JSON provider fallback, instead of phrase matching.
Single images, repeated pictures and different scenes share a validated1–16
image plan, grounded in the current story/chat and requested modifications.
Plans explicitly declare same-scene or different-scenes mode. The app rejects
conflicting prompt lists; plain counted requests default to one shared scene.
Image action instructions are visible in Settings. Native tool arguments and
fallback JSON remain internal; prepared image prompts and destinations are shown.
Queues, seeds, captured settings, cancellation, retry and regeneration are preserved.

Local UAT candidate; actual tests and real-model evidence:
docs/development/evidence/image-tools-20261115/. Existing production privacy,
minimum-OS/Intel, quarantine and real IME acceptance gates remain open.

---

# 0.1.0-uat.20261115.8 — scene prompts, queue and movable input divider

Image batches support up to 16. Direct requests such as “generate 2 pictures of a
dog walking in the forest” prepare a prompt without prior context. Story requests
can specify multiple scenes; forest/field variants prepare different prompts.
Shared scenes still reuse one prompt with different seeds. Different-scene image
instructions are visible and editable under Settings → System Prompts.

Busy submissions appear in the chat as Queued with a Delete link. LLM and image
tasks share a bounded FIFO and run automatically after earlier work completes;
queued follow-ups can use the preceding story. Captured providers remain stable,
new drafts stay intact, and future queued turns never enter earlier requests.
LLM user prompts identify their destination provider just like image prompts.

Drag the rule between transcript and input to resize the composer. The completed
gesture saves only the layout preference; unrelated settings drafts remain intact.

Local ad-hoc-signed UAT candidate. Checks and measured token usage are recorded
in the source repository under `docs/development/evidence/scene-queue-20261115/`
and `docs/usage/`. Production privacy/minimum-OS/Intel/quarantine/IME gates remain open.

---

# 0.1.0-uat.20261115.6 — short image follow-ups

After a completed story or description, commands such as “make 3 images” now
prepare one image prompt from that answer and its original request, then generate
the requested images with distinct supported seeds. Explicit “based on the story”
wording is no longer required. Count limits, Stop/error cancellation, draft
preservation and existing explicit story/chat requests remain in effect.

Local UAT candidate; evidence in the source repository:
`docs/development/evidence/implicit-image-20261115/`. Production privacy tracing,
minimum macOS/Intel, quarantine and real IME gates remain open.

---

# 0.1.0-uat.20261115.5 — provider defaults and contextual image batches

Choose one default chat provider and one default image provider in Settings;
Local Qwen and Stable Diffusion are the initial defaults. Existing chat choices
still carry into the next chat. Defaults apply when previous choices are absent.

System Prompts exposes Global system prompt and Image prompt instructions as
editable saved settings. The global text accompanies all LLM requests; image
instructions apply only to prompt preparation. Provider/chat instructions retain
their existing precedence and empty fields are respected.

After writing a story, ask “generate 3 pictures based on the story”. Requests
such as “generate an image based on the chat” and “generate 2 images based on the
chat” analyze eligible text and prepare one shared prompt. One to eight images
run sequentially with distinct supported seeds. Stop/errors discard remaining
requests and keep completed images; new drafts and unused attachments remain untouched.
Image memory reservations now honor configured resolution and remaining capacity,
so retained small images do not block later batches. The session limit is unchanged.

Local ad-hoc-signed UAT candidate; source evidence is recorded under
`docs/development/evidence/contextual-batch-20261115/`. Production privacy tracing,
minimum macOS/Intel, quarantine and IME acceptance remain open.

---

# 0.1.0-uat.20261115.3 — combined image requests and image viewing

Short replies no longer display the blank lines returned between thoughts and
answers; exact retained/exported text stays intact. Left-click a generated image
to fit it to the screen; click again or press Escape to return to the chat.

“generate one prompt for an ant drinking caffe, generate image” now runs the
selected LLM first and sends its completed prompt to the captured image provider.
Only explicit compound requests chain operations. Stop, error, truncation and
stale results cannot trigger an image; new drafts are preserved.

Removed Allow non-loopback HTTP. The configured API URL chooses HTTP or HTTPS;
old flags load safely and future saves omit them. HTTPS certificate validation
and asset downgrade/redirect protections remain.

Local UAT candidate, ad-hoc signed and not notarized. Checks and real-local-model
results are recorded in the source repository under
`docs/development/evidence/combined-image-20261115/`. Production privacy tracing,
minimum macOS/Intel and quarantine acceptance remain open.

---

# 0.1.0-uat.20261115.1 — provider controls and chat polish

Thoughts have tighter disclosure/content/answer spacing. Image prompts identify
that they go to the image model. Native Stable Diffusion requests use a fresh
seed for every explicit generation, test, retry and regeneration; compatible
image APIs refresh only an explicitly configured seed.

Qwen preview/connection tests and additional Stable Diffusion profile tests now
validate the selected draft, show progress/results beside the controls, and work
without a prior Preview click. Tests still require an explicit confirmed action;
Save does not contact providers. The system prompt editor is multiline and taller.
Sidebar icon and title both select the chat; right-click offers Rename/Delete.
The input editor has a white background and dark text/caret.

Allow non-loopback HTTP is unchanged: it permits unencrypted HTTP to a server
outside the local Mac. Loopback HTTP and HTTPS do not need that opt-in.

This is a local ad-hoc-signed UAT candidate, not notarized. Synthetic regression
and package evidence is recorded in the source repository under
`docs/development/evidence/polish-20261115/`. Production privacy tracing,
minimum macOS/Intel and real-provider/operator acceptance remain open.

---

# 0.1.0-uat.20261114.9 — chat usability revision

Grey thoughts remain visible by default, with a saved Hide thoughts by default
preference. Compact chat layout and coalesced scrolling handle long thoughts
without overlapping scroll animations. Reply actions provide Copy, targeted
Regenerate and Generate Image. Native selected-text menus provide the requested
copy/share/save/image/search actions; the composer adds Cut/Paste.

New chats inherit provider choices. Image profiles can be added, labeled, edited
and selected independently per chat. “Generate this image” uses the preceding
completed description. Provider fields include permanent resolution/default labels.

Export Chat explicitly writes one complete offline HTML file with embedded images;
image saving is in the image context menu. Suggested export names include the
chat title and YYMMDDHHmmSS timestamp, with filesystem-safe Unicode bounds.
Removed composer help, the Reset Chat menu and the standalone Generate Image
button. Sidebar icon selects; clicking the chat name opens Rename/Delete.

309 tests / 35 suites pass; release build and package signatures pass. Synthetic
GUI evidence and limitations: docs/development/evidence/usability-20261114/report.md
in the source repository. Full production privacy/minimum-OS/quarantine acceptance
remains open. This is a local ad-hoc-signed UAT candidate, not notarized.

---

# ForgetfulChat 0.1.0-uat.20261114.1

Author: SergeyFM. License: MIT.

UAT prerelease for macOS arm64. This package is intended for user acceptance
feedback; final production privacy, minimum-OS and Gatekeeper acceptance remains
open. Ad-hoc signed; not notarized. No services are installed and nothing is published.

- Replaced expanded provider forms with a selectable provider list and detail editor.
- Add Provider offers Custom OpenAI-compatible provider or Image generation provider,
  immediately selects the added entry, and permits discovery without an invalid blank model.
- Moved image configuration into the shared Providers list.
- Added credential-free Local Qwen and Local Image Generation first-launch presets.
  Existing saved settings are preserved; Add Local Providers adds missing presets to
  the editable draft. Save commits; Cancel discards changes.
- Added native Stable Diffusion WebUI image support for the local service, with bounded
  in-memory response decoding and provider-side save controls disabled in requests.
- Added explicit English conversational image requests. Ask for a butterfly picture
  description, then say “now generate a picture from this description”. The latest
  completed answer is sent to the image provider and its image appears in the chat.
  Full history, thoughts and draft attachments are excluded from that image request.
- Restored the approved bundle identifier `fm.sergey.ForgetfulChat`.

Local services: Qwen at loopback port 1235, model
`Qwen3.8-27B-U-MLX-8bit:no-mtp`; Stable Diffusion at loopback port 1237,
using its currently loaded checkpoint. The package contains no authentication tokens.

Session content remains in RAM by design. Settings and explicit user saves persist.
OS swap/diagnostics, provider records and data copied into other applications remain
outside the app's control. Final production acceptance is distinct from this UAT release.
Historical usage exports contain recorded measurements only; usage for this Codex
maintenance session is unavailable and is not estimated.

Credits: SergeyFM; development assistance by Codex and QwenBuilder/Hermes.
Codex and GPT-6.1 Sol prepared the specification. MIT license and dependency notices
are included in the ZIP. See VALIDATION.md beside the archive for checked results.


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
