# ForgetfulChat user guide

This guide covers ForgetfulChat **0.2.9**. Current screenshots come from the app
using local Inkling, Z-Image Turbo, Stable Diffusion and configured speech models
with synthetic demonstration content. Historical test evidence remains dated.

ForgetfulChat keeps conversations in memory. **Save anything you want to keep
before closing the main window or quitting.** There is no saved chat history,
reopen-last-session feature or chat import. Provider settings and interface
preferences are saved separately.

[Install and configure](#install-and-configure) · [Chat](#chat) ·
[Images](#generate-and-browse-images) · [Speech](#dictation-and-speech) ·
[Save results](#save-and-export-results) · [Controls and menus](#controls-and-menus) ·
[Troubleshooting](#troubleshooting)

## Model and image controls in 0.2.9

In Settings → Providers, star a model and save. Its provider and model become
the startup default. New Chat still inherits a valid current selection. Clear
Chat keeps the chat and image model choices. The gear beside the wider model
menu opens that model's settings.

For vision chat, large uploads are resized in memory for sending. The longest
side starts at 768 pixels and may drop to 96 to fit the context after reserving
configured output tokens. Text, framing and visual patch counts are estimates.
A provider can use a different tokenizer or reject an image.

Sent photos appear below your message. Click a preview to enlarge it. The
caption shows the filename. If the photo was resized, it also shows the original
and submitted pixel dimensions, for example `picture.png (1200x800 -> 768x512)`.
The preview uses the sanitized in-memory copy. Explicit HTML exports include
the caption.

Each numbered recreation shows the exact prompt sent to the image provider
beneath its picture. Select part of the text or use **Copy generation prompt**
to copy it all. Explicit HTML exports keep each prompt with its candidate.

Each reviewed candidate keeps its numeric similarity score in this chat.
The final reply includes the top three numbers and scores. You can ask which
images scored highest later. The latest run's scores enter normal chat context
without resending its photos. Context trimming and message deletion can
remove results.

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

Use a definite count such as “Recreate this photo in 3 turns”. Ranges,
alternatives and negative instructions can trigger a clarification. Asking
for a description or SVG does not start the photo recreation loop. If visual
analysis fails, reattach the photo and send the request again. This starts a
new run and may incur additional charges.

If you delete a question, you cannot rebuild its reply with current settings.
Send a new question and attach only the files you want that provider to see.

## Install and configure

### Install the application

1. Extract `ForgetfulChat-0.2.9-arm64.zip`.
2. Move `ForgetfulChat.app` to Applications.
3. Open the app. The packaged build is for Apple silicon and targets macOS 14+.

The app is ad-hoc signed and not notarized. If macOS blocks a trusted copy,
review the message in System Settings → Privacy & Security and use the available
approval flow. Do not disable Gatekeeper globally. See the
[release notes](docs/release/RELEASE_NOTES.md) for the actual tested platform and
remaining distribution checks.

### The easiest setup: use your agent

Your coding agent can configure the app for the providers already available to
you. Give it the [configuration guide](docs/configuration.md) and ask it to:

1. Read the installed helper's `--help`.
2. Export existing settings, or create a credential-free template for a new setup.
3. Set the correct endpoints, model IDs and credentials for your services.
4. Validate the complete configuration.
5. Import it while ForgetfulChat is closed, then reopen the app.

The helper is at
`/Applications/ForgetfulChat.app/Contents/MacOS/ForgetfulChatConfig`. A copy of
the configuration guide is inside the app at
`Contents/Resources/configuration.md`.

The helper does not install or start inference services and does not contact
providers. Have the agent keep credentials and temporary settings exports out of
shared chats, repositories and logs. An export contains credentials.

### Configure providers manually

![Current provider and model settings](img/release-model-options.jpg)

Open **Settings** using the sidebar, **ForgetfulChat → Settings** in the macOS
menu bar, or **Command+,**. Under **Providers**, choose **Add LLM Provider**,
**Add Image Provider**, **Add TTS Provider** or **Add STT Provider** as needed.
Select a provider in the list to edit it.

For a chat provider, enter the service's base URL, authentication and model ID.
Configure request paths, headers or advanced parameters only as required by that
service. Star a default model, then click **Save**. **Cancel**
discards draft changes, including live appearance previews.

Fresh installations include credential-free local presets. They are examples of
supported configurations; the app does not include those services or models. Start
and configure the corresponding servers separately. Existing saved settings load
exactly as saved, without recreating deleted profiles.

**Fetch Models** and image generation tests run only when you
request them. Tests use synthetic input and may incur provider charges. Discovery
metadata is advisory: the server ultimately decides which requests a model
supports. Saving settings does not contact a provider.

Keep chat, image, TTS and STT profiles distinct. Each kind can have its own
default. New chats inherit valid choices from the previous chat or use configured
defaults. Changing a selector affects future requests; it does not reroute an
active request.

### Transfer or reset settings

- **Export Settings** writes the complete visible settings draft, including
  credentials, to a file you choose.
- **Import Settings** replaces the complete draft. It does not merge profiles.
  Click Save to apply it, or Cancel to discard it.
- **Clear Settings** resets the draft and removes its providers. It takes effect
  only after Save; Cancel restores the committed configuration.

Settings export contains no conversations, images or audio. Keep exported files
private. Removing a chat provider and saving disconnects affected chats; select a
provider explicitly before sending again.

## Chat

![A real local Inkling response in the current app](img/release-chat.jpg)

### Start a conversation

1. Click **New Chat** in the sidebar or Welcome screen, choose
   **File → New Chat**, or press **Command+N**.
2. Select a chat provider and model in the chat header.
3. Type a request and press **Return**, or click **Send**.

Use **Shift+Return** for a newline. Enter during input-method composition commits
the composition rather than sending. Hover over icon buttons to see their action
names. A chat receives a short title after its first successful send; the sidebar
pencil lets you rename it. Type the new title and press Return to apply, or Escape
to cancel. Blank names are rejected. Sidebar rows have dedicated controls; right-
click is not required to rename or delete a chat.

Each chat retains its own draft, attachments and scroll position during the
session. Switching chats leaves their requests running. The sidebar trash action
deletes a chat and cancels its work. **Clear Chat** starts a fresh empty
conversation in its place, following the configured confirmation preference.

### Read and act on answers

Answers stream into the transcript. Markdown supports headings, lists, tables,
quotes, links and code blocks. Code blocks have **Copy** and **Save** actions.
Tables can scroll horizontally when their minimum readable width exceeds the
viewport. Links open only after an explicit click; HTML and unsupported Markdown
remain text, with no remote image loading or executable preview. Thoughts, when
supplied in a supported format, appear separately; their visibility can be changed
in Settings or with their disclosure control.

Scroll upward to pause automatic following. **Jump to Latest** returns to the
bottom and resumes it. Deliberately scrolling down to the bottom also resumes
following. Drag the divider above the composer to change its height.

An answer's controls include Copy, Speak, Regenerate, Generate Image and Delete
where available. Right-click text without a selection to act on the owning answer.
Select exact text first to copy, speak, share, save, search or generate an image
from only that selection. Share and Search pass content to external apps or
services.

Regenerate uses the original request settings and keeps the old answer until a
replacement succeeds. If the provider changed materially, choose the explicit
current-settings action before a new attempt. A retry or regeneration may be
billed.

### Queue and stop requests

You can submit more prompts while work is active using the same **Send** button or
**Return** key. Typed requests, natural-language image requests, explicit image
actions and Voice Mode utterances share the per-chat queue. A queued item appears
in the transcript with **Queued** and a trash icon; the status strip also shows
the queued count. Click that item's trash icon (**Delete Queued Prompt**) to
remove only that unstarted request. Its text context menu's **Delete** action also
removes the owning queued message. There is no separate queue window or reordering
control.

Each chat runs one task at a time. At most four operations run across the session,
with up to 32 pending submissions across the whole session, not 32 per chat. A
full queue or insufficient memory leaves the rejected draft available for
correction. A queued request captures its provider choices when submitted and
builds eligible conversation context when it starts.

Click **Stop** or press **Escape** to stop the selected chat's active generation
and audio. Completed content remains visible; a partial stopped answer is not
added to future request context. Stopping locally cannot guarantee that a remote
provider stopped processing or billing. Other chats keep running. Stop does not
clear the queue: an admitted next task can start after cancellation completes.
Delete queued items explicitly if you want to prevent them running. Deleting a
whole chat or clearing it cancels that chat's work and removes its queue.

To inspect a queued task's captured choices, use its visible provider attribution.
Changing selectors or Settings later does not rewrite a queued submission. An
image batch is one logical task; its images finish serially before the next task
for that chat starts.

The status strip shows the available elapsed time, context estimate, output limit,
approximate token speed, queue count and process memory. Hover for details.
Context and speed are estimates, not exact provider tokenizer measurements.

### Attach files

Drag a local file from Finder into the app window, including directly over the
composer. This is the attachment route; there is no separate Open/Attach file
command. Pasting into the composer inserts plain text, not file attachments.
Review its attachment chip and use its **Remove Attachment** control if needed
before sending. Rejected attachments show a reason and can be dismissed with their
close control. Attachment-only messages are supported.

Create or select a chat before dropping files; a drop without a selected chat does
not create one. Attachments rejected individually do not prevent accepted
attachments from appearing. Dropping files while Settings is displayed does not
import configuration; use Import Settings for that.

The app processes selected files locally before sending: images are resized and
re-encoded, PDFs contribute selectable text without OCR, and text may be truncated
with a visible note. Chips describe the transformation. Unsupported, oversized or
unreadable files receive an explanation. Only attach content you intend to send to
the selected provider; an attachment is included with its next user message.

Practical attachment limits and transformations:

| Source | What the app sends |
|---|---|
| PNG, JPEG or WebP | Re-encoded image, resized to at most 2048 pixels per dimension, without original metadata |
| GIF | First frame as a static image |
| HEIC | Converted in memory to PNG |
| PDF | Locally extracted selectable text; no OCR; at most 20 MiB and 100 pages |
| UTF-8 text | At most 512 KiB on a character boundary, with a visible truncation note when needed |
| Other binary file | Base64 for at most 1 MiB; larger files contribute only a filename/size note |

A message accepts up to 10 attachments and 40 MiB of aggregate source data;
source images are limited to 20 MiB each. Directories, packages and symbolic
links are refused. The final encoded request and session memory caps can reject
an otherwise acceptable combination. The
[specification](docs/SPEC.md#35-attachments-and-limits) documents the complete
file, request and decode limits.

## Generate and browse images

Configure an image provider and select it in the chat header. The app supports
OpenAI-compatible image endpoints and a native Stable Diffusion adapter.

![A real Z-Image Turbo result from the local Inkling story](img/release-images.jpg)

### Generate from a prompt

Send an explicit command such as:

```text
/imagine a quiet forest at dawn, soft natural light
```

There are three explicit image-action routes in addition to ordinary Send:

- **`/imagine <prompt>`:** type the command in the composer and Send/Return.
- **Reply button:** click the photo-with-plus **Generate Image** icon beneath an
  assistant answer to use the answer text as the prompt.
- **Text context menu:** right-click output with no selection and choose
  **Generate Image** to use the owning message, or select text first to use only
  that passage. This also works on selected text in the unsent composer: select
  the prompt, right-click and choose Generate Image.

These explicit actions use the chosen text directly with the selected image
provider. They preserve unsent composer text and attachment chips. They can queue
behind an active task. The LLM is still used for requests explicitly asking for
vector/SVG source, which produces source text rather than raster generation.

### Generate from a conversation

Try the following sequence:

```text
Write a short story about a butterfly exploring a garden.
```

After it completes:

```text
Generate two pictures based on the story, one in the garden and one in the forest.
```

Natural-language image requests first go to the selected LLM. It prepares a
validated image action for the selected image provider. In Settings, **Image
actions** offers **Native tool calling**, **Structured JSON**, and **Disabled**.
Use Structured JSON if the LLM service does not support native tools. Disabled
keeps ordinary Send text-only.

Same-scene batches reuse a prompt with fresh supported seeds; different scenes use
separate prompts. “One more” can repeat the previous image prompt. The saved batch
limit is configurable from 1 to 99; memory and provider limits still apply. Images
run sequentially. Stop cancels remaining work and preserves completed results. The
batch elapsed time covers the logical task across all its image steps; waiting in
the queue is excluded.

Provider settings control default dimensions and permitted increments/maximums. An
explicit pixel pair such as `1024x1024` in an image request can override the
default for that batch. Shape words alone do not set pixel dimensions. Use
**Provider default** when the server should choose.

![The generated image in the native viewer](img/release-gallery.jpg)

### View, navigate and save images

The transcript image is a clickable preview. Click it to open the fit-to-screen
viewer, or activate the accessible **Generated image** button (hint: Open enlarged
image). Use **Previous/Next** or the **Left/Right** keys to browse the current
chat's completed images. Click again or press **Escape** to close. Right-click the
image in either the transcript or the enlarged viewer and choose **Save Image…**
to retain it on disk. The viewer's visible buttons are Previous and Next; Save
Image is a context-menu action. Navigation stops at the ends rather than wrapping,
and newly completed images can appear in an already open viewer.

For SVG or other vector source, ask the LLM explicitly. Source is shown as text
with Copy/Save; SVG is not executed or previewed.

## Dictation and speech

![Current local speech provider settings](img/release-audio-settings.jpg)

### Configure audio

Add a **TTS** profile for reading and an **STT** profile for transcription in
Settings. Enter the service endpoint, model and authentication. TTS also supports
voice, response format, speed and sentences per request; STT can specify language.
The chat's Speech and Dictation menus show **profile — model**, including the
resolved saved default. To offer several models from one service, make a profile
for each model with **Make a Copy**. Empty menus explain that no audio providers
or models are configured.

Speech speed is a multiplier: **1.0** is normal and **1.01** is 1% faster.
Sentences per request ranges from 1 to 8. Provider-generated pauses inside a chunk
are preserved.

**Discover Voices** is an explicit request supported by some providers. Manual
voice entry remains available if the service has no voice-list endpoint. After
saving a discovered list, the chat's Voice picker can override the voice for
future speech in that session. **Default** keeps the saved provider voice;
changing the picker does not interrupt current speech or edit saved Settings.
The voice list follows the selected speech profile and model. Editing a model or
endpoint in Settings clears its previous voice/list; discover again. For oMLX,
enable **Include model in voice discovery (oMLX)** before **Discover Voices**.
An empty voice list explicitly shows the provider-default fallback.

### Every way to start speech

The following routes all use the chat's selected TTS provider:

| Target | How to invoke it | What is spoken |
|---|---|---|
| Entire assistant answer | Click its speaker (**Speak answer**) icon | Whole answer; can follow continuing generation |
| Entire assistant answer | Right-click its text without selecting a passage, then **Speak** | Whole owning answer, using the same whole-answer policy |
| Passage from an answer, thought, code block or user message | Select exact text, right-click, then **Speak** | Only the selection |
| Thought region | Right-click the thought with no selection, then **Speak** | That thought, regardless of the Speak thoughts checkbox |
| User request | Right-click its text without selection, then **Speak** | The owning request's text |
| Replies while typing or dictating manually | Turn on **Read Replies** | Current generating answer and future LLM replies, honoring Speak thoughts; no microphone started |
| Automatic spoken conversation | Start **Voice Mode** | Answers for admitted voice turns, in source order |

The composer does not offer Speak. It has no transcript speech owner. There is no
app-menu Speak command or dedicated speech keyboard shortcut; use the answer
button, Read Replies, or the text context menu.

### Speak an answer or selection

Click the speaker beside an answer to read it. Speech can follow a reply that is
still generating: it waits when caught up and continues as more text arrives. Use
that reply's **Pause/Resume** and **Stop** controls. Stopping speech leaves text
generation running. Pause preserves the current playback position; Resume
continues it. During explicit speech, one bounded next chunk may be synthesized
while the current chunk plays. These buffers remain subject to memory limits.

To hear only a passage, select it, right-click and choose **Speak**. Explicit
Speak on a thought reads that thought. **Speak thoughts** is a saved global
option, initially off, that controls thought inclusion during whole-answer speech;
it does not block an explicit thought selection.

You can open Settings while speech plays. **Pause/Resume Speech** and **Stop Audio**
remain available there.
Changed audio settings apply to future workflows.

### Stop controls: choose the right scope

| Control | Where it appears | Effect |
|---|---|---|
| Pause Speech / Resume Speech | Chat audio row, Settings and the reply currently being read, including Voice Mode | Pauses/resumes that speech without cancelling generation |
| Stop Speech | Under the reply currently being read, including Voice Mode | Ends the speech workflow |
| Stop Audio | Composer while reading/dictating; Settings audio status; Voice Mode uses its own single stop | Cancels capture, synthesis and playback for that audio workflow |
| Stop Voice Mode | The waveform button while Voice Mode is active | Ends Voice Mode |
| Stop | Beside Send while generation is active | Stops the selected chat's active generation and audio; admitted queue entries remain |
| Escape in the chat | Keyboard, outside input-method marked-text composition | Stops chat generation and audio; in the viewer, Escape closes the viewer |

Stopping audio does not unsend already queued chat turns. Remove those queued
items separately. A chat switch cancels its audio workflow, even though ordinary
chat generation continues in the background.

### Dictate into the composer

1. Select an STT provider.
2. Click the microphone (**Dictate**) and grant microphone permission if requested.
3. Speak, then click the same microphone/stop-circle button, now labelled
   **Finish Dictate**.
4. Review the recognized text appended to your draft before sending it.

Dictate does not send the draft. While transcription is pending the button is
labelled **Cancel Dictate**; click it to discard the pending result. Stop Audio
also cancels it. Switching chats also cancels the workflow. If access was denied,
review the app's microphone permission in macOS settings; typing remains
available.

### Use Voice Mode

Select chat, STT and TTS providers, then click **Voice Mode**. Speak an utterance
and pause. Voice Mode detects the end after the STT profile's silence delay
(default **2 seconds**) following detected speech, then transcribes and submits
it automatically. Set **Voice Mode silence delay** in the STT provider settings
to **0.5–10 seconds** if you need more time to think or speak. You can also click
**Finish Utterance** (waveform-with-microphone) to finish explicitly without
waiting for silence. Noise and microphone levels affect silence detection; a
capture also has hard duration and size limits.

Recognized utterances enter the normal chat queue and answers are spoken in
bounded chunks. The mode can capture a subsequent utterance while the model
generates. When answer speech becomes ready, a detected partial utterance is
finished and admitted before playback; a silent capture is skipped. The microphone
pauses during playback to avoid feedback, then recording resumes while Voice Mode
stays active and its microphone is unmuted. **Mute Microphone** discards the
current capture or pending recognition and stops listening until **Unmute**;
already submitted requests and spoken replies continue. **Pause Speech** pauses
the spoken reply separately. Dictate uses explicit Finish Dictate instead of silence-based
endpointing.

**Stop Audio** ends recording, synthesis and playback. Already admitted chat
requests continue unless you also stop chat generation. Audio is processed in
bounded RAM and is never staged to a recording file by the app. Your STT/TTS
providers receive the audio or text required for their requests.

![Actual local speech playback paused](img/release-speech.jpg)

### Speech controls and saved thinking levels

The bottom row offers Dictate, Read Replies and Voice Mode, plus the selected
speech model's voice list. Pause/Resume and Stop appear while reading, including
selected passages. During Voice Mode, its own button is the single bottom stop,
followed by Mute/Unmute, Finish Utterance and Pause/Resume, before the voice picker.
Settings keeps active speech controls accessible. Hover help explains icons even
when they are disabled and does not take focus.

**Speak thoughts** is saved across chats and launches. Enable it for whole-answer
reading, Read Replies and Voice Mode; disable it for answers only. A failed save
keeps the previous value. The checkbox is unavailable during a Settings draft.
Only this Boolean is saved; conversations and speech remain in memory.

**Read Replies** reads new LLM answers without starting the microphone. Enable it
during generation to read from the beginning and follow new text. It does not
replay completed history. Pause/Resume remains available. Stop Audio, pressing
Read Replies again, or leaving the chat turns it off; opening Settings retains it.

The bottom-right thinking picker displays the exact native choice from API
metadata or a researched manual declaration. Selecting a level saves this
provider/model's default for future chats and restarts. Captured requests retain
their original values. Close Settings before changing it here. A native `none`
level can mean minimum reasoning rather than disabling it; use only the declared
options and the serving API's documented wire mapping.

In Settings, click a curated model's gear for temperature, Top P, context/output
limits and thinking. Temperature defaults to1; blank model values inherit the
provider. **Add Level** and remove controls edit the manual native list, with
Save/Cancel semantics. No universal model-name-based thinking list is assumed.
See the [configuration skill](docs/configuration.md) when metadata is missing.

STT **Voice Mode silence delay** defaults to2 seconds; increase it to wait longer
before submission. Finish Utterance submits sooner; the recording hard cap stays
in force. STT language may remain empty for automatic provider detection.

## Save and export results

Choose an explicit action before ending the session:

| What to retain | Action | Result |
|---|---|---|
| Retained conversation | Export Chat in the header | One offline HTML file, including thoughts and embedded images |
| Generated image | Save Image in its menu or viewer | Image bytes at the destination you select |
| Selected text or owning answer | Save as Text File from its context menu | UTF-8 text file |
| Code or vector source | Save on the code block | Source text with a suitable extension |
| An answer-derived file | Save on its file card | The selected file; a remote file is fetched only after Save |

The header's export icon is **Export Chat**, not a generic Share dialog. Export
includes the retained transcript, thoughts and embedded image bytes in one file;
it makes no external fetches and creates no sidecar folder.

Code blocks expose separate **Copy** and **Save** buttons. Copy copies that
block's exact source. Save selects a suitable extension from its language/source;
**Save as Text File** in the text context menu remains the plain-text action.
Answer-derived file cards show their filename, known size and any validation
error. Remote cards show **URL — fetch only on Save**. Their **Save…** action
fetches into bounded RAM before presenting a destination; their separate **Open in
Browser** action hands the URL to your browser. Unsupported or blocked remote URLs
are explained beside the card. The app never automatically opens a file, executes
code, renders SVG, or fetches ordinary Markdown images.

Export does not create a resumable session. Files saved outside the app remain
after it quits. A cancelled save panel does not save the content. Suggested names
include a chat title and timestamp; you can change the destination or filename.

Copy, Share, Search and Open in Browser explicitly hand content to other systems,
which may retain it. The app's session cleanup does not erase those copies.

## Appearance, prompts and limits

**Appearance & Behavior** provides theme, fonts, initial thought visibility,
confirmation preferences, prompt history, memory allowance and related controls.
The optional completion sound defaults to successful tasks taking at least 60
seconds; its threshold can be changed. Failed or stopped work does not beep.

Ordinary images and loop candidates show the exact generation prompt beneath
the picture in smaller, secondary text with a thin vertical rule. Select the
text or use **Copy generation prompt**. With history enabled, start with Up
in an empty composer. Up and Down browse until you edit the recalled text.
End moves to the end of the current line. Shift+End extends the selection.

**System Prompts** exposes the global LLM instruction and image action/prompt/
scene instructions. **Context & Generation Limits** in provider settings controls
request context, output bounds and model overrides. Older completed exchanges may
be omitted from a bounded request while remaining visible in the transcript.
Thoughts, incomplete answers and image turns do not become ordinary chat context.

The session memory allowance covers retained payloads and operation reservations,
not the app's entire physical memory footprint. Lowering it does not silently
delete content; further growth can be refused until it fits. Large image batches
may reach a cap even when their count is within the configured limit.

![The saved sidebar theme switch in dark appearance](img/release-dark.jpg)

## Provider and settings reference

Use the section picker at the top of Settings to switch between **Providers**,
**System Prompts**, and **Appearance & Behavior**. You can scroll the selected
provider's details independently of its list. Invalid values display adjacent
validation messages. Save is disabled for unchanged or invalid drafts; a failed
save keeps the draft available for correction.

### Manage profiles and models

The Providers list has separate **LLM Providers**, **Image Generation Providers**
and **Audio Providers** groups. Click a row to edit it. Each row has pencil
(**Rename provider**) and trash (**Delete provider**) buttons. Rename opens a name
dialog; type a nonblank name and choose Rename or Cancel. Delete is staged until
Settings Save and may request confirmation. Provider detail panes also have
**Delete Provider** or **Remove Image Provider**; **Make a Copy** duplicates the
selected configuration so you can adapt a second profile.

For LLMs, **Add Manual Model** creates an exact editable model entry. The curated
list shows each selected model with gear and remove icons. **Fetch Models** opens
a searchable full catalog showing selected and unselected models; Add/Remove
changes only the draft until Save. Fetch reads metadata, not model inference.
Available context/output capacities, explicit thinking declarations and sampling
defaults are retained. The model gear can apply reported sampling defaults
explicitly; missing information stays unreported. Discovery does not prove that
generation succeeds, and it preserves manual overrides.

The model star selects the default LLM and provider; **Default for image
generation** does the same for images. Audio has **Default TTS provider** and
**Default STT provider** pickers. Choosing **First configured profile** leaves the
default unset and uses the first available profile of that kind. In a chat, the
STT/TTS menus display the resolved **provider — model**, without a Default prefix.
Selecting another profile is a session override, not a provider-list edit. Each
audio model has its own profile/voice list; duplicate a profile to configure
another model at the same service.

### Connection, request and model controls

| Control | Purpose and use |
|---|---|
| Display name | Human-readable profile name; separate from the actual model ID |
| Base URL and operation paths | Match the service's root and relative operation routes; HTTP or HTTPS follows the URL directly |
| Authentication | None, Bearer token or Custom header; enter the header name for a custom-header service |
| Token / secret and Show/Hide | Enter a credential; LLM Show reveals it locally and Hide masks it again |
| Add Header / Remove | Add or remove provider-specific HTTP headers; mark sensitive values Sensitive so they stay masked |
| First byte / Idle / Total timeouts | Bound response startup, silence during transfer and overall operation duration; use seconds |
| Temperature / Top P / Seed | Temperature defaults to 1 (also when blank); Top P and Seed stay optional; per-model temperature can inherit or override |
| Thinking API format / Add Level / Default thinking level | Edit the model’s API/manual supported names and saved default; see the controls above |
| Stop sequences | Up to four sequences, one per line |
| Extra JSON parameters | Provider-specific object fields; use only parameters supported by your endpoint |
| Provider system prompt | Provider-specific instruction, combined with the global instruction |
| Thought parsing | auto, native, markers, both or off; use native field paths or opening/closing markers to match the model's response |
| Image actions | Native tool calling, Structured JSON fallback, or Disabled for natural-language image requests |

Under **Context & Generation Limits**, set the context window and optional
generation limit/parameter. **Use Reported Context** falls back to the selected
model's discovered context capacity; **Use Reported Output Maximum** fills its
reported maximum output. Unreported values stay unavailable. Expand **About
context and generation limits** for the explanation.

Each model's **Model Token Overrides** can override context, generation limit and
parameter independently. Blank inherits the provider setting. Output limits can
include reasoning tokens. A model's reported capacity is an upper bound, not a
promise of reliable performance at that size.

### Image provider controls

Choose **Image API** to match OpenAI-compatible images, Stable Diffusion WebUI,
or **mfluxible native**. Set **Image operation path**, **Image model ID**, **Default
image resolution**, **Width and height increment (px)**, **Maximum resolution**,
**Response format**, authentication, headers, timeouts and additional JSON as
needed by the service. Default resolution accepts `WIDTHxHEIGHT`; blank or `0`
lets the provider choose. Valid explicit dimensions must satisfy the configured
increment and maximum. Response-format selection must match what the server
returns; no local server or model is installed by choosing a profile.

For mfluxible, use the server root without `/v1` and operation path
`mfluxible/v1/images/generations`. The native adapter sends nonstreaming JSON
with explicit width/height in multiples of16 and actual steps. Native bounds
are1–200 steps. Other dimensions are rejected locally rather than rounded. The
separate OpenAI-compatible route ignores steps on the checked0.9.3 server.
Existing saved profiles are not rewritten; choose the native API and re-enable
Steps with the verified value when upgrading an existing Z-Image profile.

**Z-Image Turbo intentionally has no Guidance field.** Its checked health metadata
reports supports_guidance:false and default_steps9. The native API rejects a
guidance field for this distilled model. Other models may support guidance;
verify the exact server/model before enabling it in Generation controls. Do not
infer API support just because another model exposes the same parameter name.

![Current native image profile](img/release-image-settings.jpg)

![Only the verified Steps control is enabled for Turbo](img/release-image-controls.jpg)

### Preview and test a provider

The LLM editor has no Connection Test section. **Fetch Models** reads metadata
without generating a response. The image editor offers **Preview Test Request** and **Generate Test Image**; confirm
Generate Test Image to dispatch it. Test images are discarded after the test.
These are generation requests and can incur a charge. They use the selected
settings draft, not conversation text, and do not commit it. Cancel the
confirmation dialog to send nothing.

TTS voice discovery is separate: choose **Voice discovery path** and **Discover
Voices**, then deliberately choose a result under **Discovered voice** and Save.
Enable **Include model in voice discovery (oMLX)** when the API requires it.
Discovery fetches that exact model's list and preserves the selected voice.
Changing a model/endpoint clears stale voices. TTS supports MP3, WAV, AAC and FLAC
response formats and speed from 0.25× to 4×. STT **Language (optional)** may be
left blank for provider detection. Audio profiles have their own authentication,
custom headers and deadlines.

### Prompt and appearance controls

**System Prompts** exposes four editable instructions: Global system prompt, Image
action instructions, Image prompt instructions and Different-scene image
instructions. Save applies them to future requests. Existing queued/in-flight
requests retain captured configuration. An empty global instruction adds none.

In **Appearance & Behavior**, choose System/Light/Dark, UI size (11–17 points),
message font and size (12–24), code font and size (10–20), initial thought
visibility, Up/Down prompt history, deletion confirmation and quit confirmation.
Appearance changes preview immediately; Cancel restores the saved appearance. The
fonts fall back to system equivalents when unavailable.

**Maximum images per batch** is 1–99. **Beep when a long task completes** and
**Beep after (seconds)** control the short success tone (1–86400 seconds, default
60). **Characters per estimated token** calibrates displayed approximate output
speed; it does not change a server tokenizer. **Session memory limit (MiB)**
accepts 64–16384, default 256, and applies after Save.

### Settings storage and recovery

Saved settings normally live at `~/Library/Application
Support/ForgetfulChat/config.json`. The settings directory is private to the
account (0700) and its file uses mode 0600. Credentials are stored in this
configuration; the app does not promise Keychain-only storage. Use the CLI or GUI
to validate and atomically replace settings rather than editing the live file
while the app is open.

If saved settings cannot be loaded, recovery mode disables writes and network
actions and displays a repair notice. Close the app, preserve the original file
privately, and have your agent diagnose the schema/validation problem. Reopen
after repair. Import is not a bypass that silently destroys a corrupt file. For
exact CLI syntax and settings schema, use the bundled helper's **--help** and the
[configuration reference](docs/configuration.md).

## Controls and menus

Buttons with icons have names on hover and accessibility labels. Context menus
appear with right-click or Control-click on the target. Menu items apply to the
focused text view; selection matters.

| Task | On-screen route | Menu or alternative route |
|---|---|---|
| Create chat | New Chat in sidebar; New Chat on Welcome | File → New Chat; Command+N |
| Open Settings | Settings in sidebar; Open Settings in a missing-provider notice | ForgetfulChat → Settings; Command+, |
| Rename / delete chat | Pencil / trash on its sidebar row | Rename: Return applies, Escape cancels; no chat-row context menu |
| Clear selected chat | Header eraser, Clear Chat | Confirm Clear and Start New Chat if requested |
| Export selected chat | Header export icon, Export Chat | Native save panel chooses output; no app-menu export shortcut |
| Send or queue | Send beside composer | Return outside marked-text input |
| Remove pending task | Trash beside Queued request | Delete on that queued message's text context menu |
| Stop current chat/audio | Stop beside Send | Escape in the chat, outside marked-text input |
| Remove a message | Trash on user row or beneath assistant answer | Delete in its text context menu; deletes the whole owning message |
| Copy answer | Copy reply icon under answer | Select text then Copy, or no-selection output context Copy for the owner |
| Regenerate / retry | Regenerate reply icon; Retry / Use Current Settings on eligible errors | Review Settings opens configuration for a corrective action |
| Generate raster image | Reply's Generate Image icon | `/imagine` + Send; natural-language Send; Generate Image context menu on selected composer/output text or owning output |
| Read speech | Speak answer icon | Speak in transcript context menu; see the speech target table above |
| Pause / resume / stop speech | Controls beside the active answer's speaker | Stop Audio in chat or Settings ends audio; there are no speech keyboard shortcuts |
| Dictate / finish / cancel dictation | Microphone control changes label with its state | No dictation menu command or shortcut |
| Voice Mode / finish utterance | Waveform control, then Finish Utterance | Stop Voice Mode on waveform; Stop Audio ends audio |
| Enlarge / close image | Click image; click enlarged image to close | Accessible Generated image / Close enlarged image; Escape closes |
| Browse images | Previous / Next in viewer | Left / Right arrows in viewer |
| Save image | Right-click preview or enlarged image → Save Image… | Native save panel; not an automatic download |
| Copy / save code | Copy / Save on its code block | Selected text also has the standard text context actions |
| Save or open a file card | Save… / Open in Browser on that card | Remote fetch requires Save; browser handoff is explicit |
| Quit and forget | Main-window close button | Command+W; ForgetfulChat → Quit ForgetfulChat / Command+Q |

### Text context menus

On transcript output, the menu offers **Copy**, **Delete**, **Speak**, **Share**,
**Save as Text File**, **Generate Image** and **Search with Google**. With a
selection, text actions target that exact selection; without one they target the
owning message, with the thought-specific speech behavior described above.
**Delete always removes the owning message**, even if you selected only a word. It
is not a text editor operation and has no undo route.

On the composer, the menu offers **Copy**, **Cut**, **Paste**, **Share**, **Save
as Text File**, **Generate Image** and **Search with Google**. Except for Paste,
these require a selection. Paste inserts plain text at the selection or insertion
point. It does not import rich text or file attachments. Standard **Command+C**,
**Command+X**, **Command+V**, **Command+A** and composer **Command+Z** use native
text editing where applicable; Cut/Paste edit only the composer. There is no
application-wide conversation undo or Delete-key message command.

Copying through the app marks clipboard content as transient/concealed where the
platform supports it. On normal quit, the app clears only the matching clipboard
content it still owns, preserving later copies from other apps. Clipboard managers
or explicit Share/Search destinations may keep their own copies.

## Keyboard reference

| Key | Action |
|---|---|
| Command+N | New Chat |
| Command+, | Settings |
| Return | Send or queue the composer request, outside marked-text composition |
| Shift+Return | Newline |
| Escape | Stop selected chat generation and audio, outside marked-text input; in image viewer close; in inline rename cancel |
| Left / Right in image viewer | Previous / next image |
| Up / Down in composer | Start recall from empty input when enabled, then browse until edited |
| Home / End in composer | Beginning of draft / end of current line. Shift extends selection |
| Command+C / X / V / A / Z | Native copy / cut / paste / select all / composer undo, where applicable |
| Command+W / Command+Q | Close the main window / quit and forget the session, with confirmation when enabled |

## End a session

Closing the main window ends the session, even if Settings is open. The default
confirmation asks whether to quit and forget. Cancel preserves the session;
confirming cancels work, releases chat content and quits. There is no automatic
save at shutdown and no session restoration after a crash.

The RAM-only contract governs app-controlled storage. It cannot erase operating
system swap, backups, crash records, clipboard-manager history, browser records
or provider-side retention. Use trusted providers and destinations appropriate
for your data. For the detailed boundary, see
[Privacy in the specification](docs/SPEC.md#9-privacy-and-persistence-contract).

## Troubleshooting

| Symptom | What to check |
|---|---|
| Send is unavailable | Select a configured chat provider/model; enter text or attach a file. Check for settings recovery mode. |
| Cannot connect | Confirm the service is running and the base URL, path, model and authentication match it. Local presets do not start servers. |
| Authentication error | Review the provider credentials and headers in Settings; save before making a new chat request. |
| Image tool fields rejected | Select Structured JSON under the LLM provider's Image actions if supported by that service. |
| Image generation fails | Check the image endpoint/model, dimensions, provider response and memory allowance. Try one smaller image. |
| No speech or dictation | Select TTS/STT profiles, check endpoint/model/voice, output volume and microphone permission. |
| Context or memory limit reached | Reduce attachments, requested output or image size/count; start a smaller chat or review configured limits. |
| CLI import refused | Close the GUI and validate the file first. A corrupt existing configuration needs deliberate recovery; do not overwrite it blindly. |
| Conversation missing after reopening | Expected behavior: sessions are not persisted. Save or Export before quitting next time. |

Inline errors preserve useful partial results where possible. A transient failure
may offer Retry. For invalid settings or authentication, correct the configuration
before starting a new request. Do not post settings exports containing credentials
when reporting a problem.

[README](README.md) · [Configuration reference](docs/configuration.md) ·
[Provider contract](docs/provider-api.md) · [Release notes](docs/release/RELEASE_NOTES.md)


### Immediate light/dark switch

The standard oval switch beside Settings in the sidebar slides between light
(left) and dark (right). Sun/moon icons identify the two appearances. It stays
in the same Settings row while viewing Welcome, a chat or Settings. There is no
additional header row. The choice saves immediately; Cancel discards other
Settings edits while retaining this explicit save. System appearance remains
available under Appearance & Behavior.


### Provider selection and prompt language

Click the provider name or description in Settings to open that exact profile.
The selected row is highlighted; rename/delete icons have independent actions.
This works within each category and across chat, image, TTS and STT providers.
Selecting a row does not change the default provider or contact it.

Built-in image instructions use your current language unless you ask for another
language. English is a fallback when no language can be determined. Exact older
built-in English-only instructions upgrade when loaded; Save persists the change.
Custom instructions and intentionally empty global/provider prompts remain yours
to edit. The app does not translate or make a separate language-detection request.


### Metadata imported by Fetch and Add

The catalog shows reported context/output capacities and thinking levels before
you add a model. Adding retains its metadata; Settings Save persists it.
The model gear shows explicit thinking declarations, advertised parameter names
and capability flags. Reported temperature and Top P defaults remain informational
until you click Use Reported Sampling Defaults. This changes only the reported
values in that model's draft override; Save/Cancel still apply. Top P can also be
edited per model, with blank inheriting the provider. Fetch never changes your
existing manual generation preferences. Renaming a model clears old API metadata.

Not reported means the API omitted or supplied invalid metadata, not that every
thinking level is supported. A parameter named reasoning is not a level list.
For the checked local oMLX list, Inkling reports262144 context tokens, but no
thinking levels or maximum output. Use the configuration skill's research steps
for missing declarations; do not infer them from the model name. Reported context
is a metadata capacity, not a measured safe runtime allocation.

### Image guidance and sampling steps

The chat image menu shows **provider — model**, without a Default prefix. Supported
**Guidance** and **Steps** fields sit beside it. Press Return after a numeric edit
to save that image profile's default for future requests. Current image requests
keep their captured values. Unsupported fields are hidden.

In Settings, select the image profile and open **Generation controls**. Enable only
wire parameters documented for the exact model/API and set the desired values.
Native Stable Diffusion uses cfg_scale and steps; mfluxible native uses steps and
model-dependent guidance; generic image APIs start with
no assumed support. Values share Additional JSON parameters. Changing the model,
endpoint or API clears old control declarations/values; configure the replacement.
The input/output separator now follows window-space mouse movement as it resizes.
