# ForgetfulChat

<img src="img/ForgetfulChat.png" alt="ForgetfulChat icon" width="112">

**Talk it through. Picture the idea. Leave no automatic chat history.**

Chat, generate images, and use speech with providers you choose. Conversations,
drafts, attachments, generated images and audio stay in RAM. There is no automatic
chat history or session recovery. Export a conversation or save an individual
result when you want to keep it; close the main window or quit to forget the session.
Provider settings and interface preferences persist.

![ForgetfulChat 0.2.8: local Inkling and Z-Image Turbo in the app](img/release-story-images.jpg)

**Sound on.** Hear replies, dictate a question, or talk in Voice Mode.
**Ideas into pictures.** Connect an image provider and generate from your chat.
**A fresh start when you quit.** Chats live in memory; save or export only what you choose.

[User guide](USER_GUIDE.md) · [Agent configuration](docs/configuration.md) · [Release notes](docs/release/RELEASE_NOTES.md)

[Download ForgetfulChat 0.2.9 for Apple silicon](https://github.com/SergeyFM/ForgetfulChat/releases/download/0.2.9/ForgetfulChat-0.2.9-arm64.zip) · macOS 14 or later · Ad-hoc signed, unnotarized

**New in 0.2.9** — Choose a default model, compare generated images with
a reference photo and copy the exact prompt beneath each picture. Press Up
in an empty composer to recall a prompt when history is enabled.

The ZIP contains only `ForgetfulChat.app`, `LICENSE`, `README.html`,
`provider-configuration-skill.md` and `settings.example.json`.
The illustrated HTML includes the guide, release notes and
[third-party notices](docs/release/THIRD_PARTY_NOTICES.md).

The screenshots show real local-model output with synthetic demonstration
prompts: Inkling's woodland story and pictures from Z-Image Turbo and Stable
Diffusion. Six chat models, two TTS models and Whisper were checked through the
app's production components. See [the release report and limits](docs/development/evidence/release-20261206/report.md).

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

## Interface and setup updates

The native light/dark switch stays beside Settings in the sidebar on every
screen; it never moves and adds no header row.
The choice saves immediately, including while editing Settings; Cancel still
discards other edits. System appearance remains available in Appearance & Behavior.

Settings → Providers shows your selected models as compact rows. Use the gear
for model temperature, thinking and token overrides, or the trash icon to remove
one. **Fetch Models** opens a searchable catalog with Selected/Add controls;
it reads model metadata only and never runs inference. Add Manual Model remains
available. Model-list edits apply with Settings Save; Cancel discards them.
Advanced transport, provider defaults, thought parsing and token limits remain
available in expandable sections. The LLM Connection Test section has been removed.

Provider names are explicit selection buttons: click any chat, image, TTS or STT
profile to open its settings. Rename/delete icons remain separate. Built-in image
instructions follow your language (or the language you request); English is only
a fallback. Earlier unmodified built-in instructions upgrade automatically.

Fetch also carries available API metadata into added models: context/output
limits, explicit thinking levels, capabilities and supported parameter names.
Reported temperature/Top P defaults can be applied deliberately from the model
gear. Missing fields say Not reported; discovery preserves your overrides.
The configuration skill includes thinking research, complete audio examples,
roundtrip checks and a reasoning-aware setup smoke test.

Each new release ZIP includes an offline **README.html** with embedded images,
**provider-configuration-skill.md**, and **settings.example.json**. The
[developer example](docs/settings.example.json) is a sanitized export of saved settings; replace its endpoints and model IDs before use.
Personal exports include secrets and must stay private. The
[configuration guide](docs/configuration.md) explains the complete schema and CLI.

## What it does

- **Chat with your own models.** Configure local or remote OpenAI-compatible
  services, switch providers and models, attach files, and read streamed Markdown,
  tables, code and separately displayed thoughts.
- **Generate images in the conversation.** Send `/imagine a quiet forest at dawn`,
  use Generate Image on a reply, or ask for pictures based on a story. Browse
  results in the image viewer and save only the images you choose.
- **Talk and listen.** Dictate into the composer, use Voice Mode, or speak an
  answer or selected text. Reading and Voice Mode support Pause, Resume and Stop;
  microphone Mute and a configurable silence delay control listening.
- **Set model behavior.** Provider/model temperature defaults to 1; supported
  thinking choices share a saved bottom-right picker.
- **Keep control of the session.** Queue requests, stop generation, regenerate
  a reply, delete messages, and export the retained chat as one offline HTML file.

No model weights, inference server, subscription or API credentials are bundled.
You supply compatible services; provider requests and explicit tests may incur charges.

### Z-Image Turbo: steps without guidance

That is intentional: Turbo is guidance-distilled, and the checked server reports
no guidance support. Use **mfluxible native** for the Steps control to take effect;
mfluxible's OpenAI-compatible endpoint ignores that extension. New presets use
the native endpoint with9 steps. Existing profiles remain unchanged: select
mfluxible native, verify the root/path and enable Steps in Settings when upgrading.
See the [setup guide](docs/configuration.md) and
[server API](https://github.com/wesbiggs/mfluxible/blob/main/docs/api.md).

## Install

Use the current build from the local `release/` folder or the repository's
GitHub Releases area. The packaged app targets **Apple silicon (arm64)** and
requires **macOS 14 or later**.

1. Extract the release ZIP for your Mac.
2. Move `ForgetfulChat.app` to Applications and open it.
3. Configure at least one chat provider and model in Settings, then create a chat.

The app is ad-hoc signed and **not notarized**. macOS may require approval in
System Settings → Privacy & Security for a trusted download. Do not disable
Gatekeeper globally. Minimum-OS runtime, Intel and quarantined-download validation
remain separate from the accepted local build; see the release notes for test scope.

Building from source is also supported; see [Development](#development).

## Configure with your agent

The easiest setup is to ask your own coding agent to configure ForgetfulChat for
the services and models available on your machine. The app includes a settings
CLI and a configuration guide. For example:

> Configure ForgetfulChat for my chat, image and speech services. Read
> `docs/configuration.md` and the installed `ForgetfulChatConfig --help` first.
> Preserve my existing profiles, validate the settings, and import them while
> the app is closed. Keep credentials and settings exports private.

The installed helper is
`/Applications/ForgetfulChat.app/Contents/MacOS/ForgetfulChatConfig`.
The [configuration guide](docs/configuration.md) explains template generation,
validation, import/export, and how agents can adapt endpoints and model IDs.
It is also bundled at `Contents/Resources/configuration.md`.

For manual setup, open **Settings → Providers**, add the appropriate provider
kind, enter its endpoint, model and authentication, then **Save**. Fresh installs
include credential-free local presets; the corresponding services must already
be running. Existing saved configurations load as saved.

![Current provider settings](img/settings.jpg)

Chat, image generation, text-to-speech (TTS) and speech-to-text (STT) use separate
profiles. Settings edits remain a draft until Save; Cancel discards them.
Import replaces the complete draft, and Clear Settings empties its providers.
Settings exports include credentials, so treat them as private files.

## A few things to try

**Chat and attach:** create a chat, select a provider/model, type a question and
press Return. Shift+Return inserts a newline. Drop a document or image into the
window to attach it; inspect the attachment chip before sending.

**Illustrate a story:** ask for a short story, then ask “Generate two pictures
based on the story.” A compatible LLM prepares image actions for your selected
image provider. Native tool calling is the default; Structured JSON is an
explicit fallback for services without tools. Batches run sequentially, up to
the configured limit of 99 images.

**Listen:** configure TTS and select it in the chat, then click the speaker beside
an answer. It can follow an answer that is still streaming. Configure STT to use
Dictate or Voice Mode; microphone access is requested when capture starts.

![Current local speech settings](img/release-audio-settings.jpg)

**Keep a result:** use Export Chat for one offline HTML file, right-click an image
to Save Image, or use Save on code and file cards. The [user guide](USER_GUIDE.md)
covers these workflows and keyboard shortcuts in detail.

## Privacy boundaries

ForgetfulChat has no automatic conversation database, content logging, cloud sync
or background chat recovery. Network traffic uses ephemeral URL sessions; content
is processed in bounded memory. Explicit Save, Export, Copy, Share, Search and
Open in Browser actions transfer content to a destination you choose.

“RAM-only” describes the app's storage behavior. It does not guarantee erasure of
macOS swap, crash reports, backups, clipboard managers, external applications or
provider-side records. A remote provider receives the content needed for your
request, including eligible conversation context and selected attachments.
Choose providers according to your retention requirements. Saved settings may
contain credentials; they are separate from conversation content.

The [specification](docs/SPEC.md) defines the contract, and the
[privacy protocol](docs/testing/privacy.md) records verification scope and limits.

## Development

The app is written in **Swift**, with a native **SwiftUI and AppKit** interface.
It uses Foundation/URLSession for networking, AVFoundation for audio, and Apple
frameworks for image and document processing. **Swift Package Manager** builds
the core library, GUI and settings CLI. There are no third-party app runtime
dependencies, embedded browser or bundled JavaScript runtime. The package uses
Swift language mode 5 with a Swift 6 toolchain.

The design separates chat state, provider transport, parsing, settings persistence
and explicit saves. MainActor owns UI state; immutable request snapshots preserve
provider choices during concurrent work. Incremental SSE parsing, semantic settings
validation, bounded buffers and memory reservations, cancellation identities and
late-response rejection address streaming and resource failure cases. Synthetic
provider fixtures and Swift Testing support focused checks. The project maintains
an approved specification, stable requirement IDs and dated acceptance evidence;
see the [coding standards](agents/CODING_STANDARDS.md) and
[architecture](docs/diagrams/architecture.svg).

Build prerequisites: macOS, Command Line Tools or Xcode, a Swift toolchain with
Swift Testing, and Python 3 for documentation checks and packaging. The tested
wrapper handles the selected toolchain and SDK; it installs no tools.

```sh
sh scripts/build.sh -c release
.build/release/ForgetfulChatApp

# Run a focused check, or omit --filter for the complete core suite.
sh scripts/test-core.sh --filter AppShellTests
python3 scripts/check_docs.py

# Choose an unused version; existing release directories are preserved.
python3 scripts/package_release.py --version 0.2.9
```

Packaging writes one ZIP under `release/<version>/` and prints its SHA-256 digest. Its explicit allowlist excludes repository
history, private fixtures and credentials. Packaging does not publish anything.
The [acceptance matrix](docs/testing/acceptance.md),
[requirements register](docs/requirements-and-tests.md) and
[current checkpoint](docs/development/RESUME.md) distinguish measured results
from checks still open.

## Why this project exists

ForgetfulChat started as a test of multiagent development approaches using
**Hermes with subagents**, rather than as a planned standalone product. In the
author's assessment, that experiment essentially failed: the project ultimately
needed to be finished with **Codex and GPT-6 Sol**. The experience also prompted
work on **Zuht**, the author's own agent orchestration platform.

That history explains both the app and its detailed development evidence.
Hermes/QwenBuilder, local Qwen and remote GPT workers contributed along the way;
Codex and **GPT-6.1 Sol** are credited for specification preparation.

## Development token usage

Observed development usage through **26 November 2026, 09:08 Moscow time**:

| Evidence source | Input tokens | Output tokens | Observed total |
|---|---:|---:|---:|
| Hermes project ledger | 825,974,667 | 21,892,500 | 847,867,167 |
| Later Codex task exports | 92,582,283 | 290,843 | 92,873,126 |
| Available native Codex project sessions | 814,252,356 | 3,335,805 | 817,588,161 |
| **Observed subtotal** | **1,732,809,306** | **25,519,148** | **1,758,328,454** |

This is a partial measured subtotal, not complete lifetime usage or a cost
estimate. Overlapping exports were counted once. Cached input (1,608,144,648)
and reasoning output (10,938,762) are included subsets. Repeated context is
counted on each call; missing records and work after the cutoff are excluded.
Detailed accounting files are retained locally and excluded from public source
and future release packages.

## License

Copyright © 2026 **SergeyFM**. Distributed under the [MIT license](LICENSE).
See [third-party notices](docs/release/THIRD_PARTY_NOTICES.md) for assistance and
asset credits.

Audio choices show the profile and exact model, including saved defaults. Each
audio model has its own profile and voice list; empty menus explain missing
configuration. oMLX voice discovery can include the model explicitly. See the
[configuration guide](docs/configuration.md) for researched thinking controls and
a complete settings example.

Image choices show **provider — model**. Supported Guidance/Steps controls appear
beside the choice and in Settings; press Return in chat to save defaults for
future requests. Unsupported controls stay hidden. The input/output divider uses
a stable mouse baseline while resizing. The provider-configuration skill includes
image parameter support and exact wire-key setup; this update was not rehearsed
with an agent or a local model.
