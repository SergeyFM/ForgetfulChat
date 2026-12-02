# Configure ForgetfulChat, including with an LLM agent

Settings → Import Settings and Export Settings use the same complete JSON format
as the command-line helper. Export includes the entire visible settings draft,
including API keys and sensitive headers. Keep exports private. No chats, drafts,
thoughts, images or audio are exported. Import replaces the whole draft, without
merging; Save applies it atomically and Cancel discards it. Removed chat providers
disconnect their chats. Active requests keep captured settings.

For an agent, use the helper shipped inside the application bundle:

```sh
"/Applications/ForgetfulChat.app/Contents/MacOS/ForgetfulChatConfig" --help
"/Applications/ForgetfulChat.app/Contents/MacOS/ForgetfulChatConfig" template ./settings.json
"/Applications/ForgetfulChat.app/Contents/MacOS/ForgetfulChatConfig" validate ./settings.json
"/Applications/ForgetfulChat.app/Contents/MacOS/ForgetfulChatConfig" export ./previous-settings.json
"/Applications/ForgetfulChat.app/Contents/MacOS/ForgetfulChatConfig" import ./settings.json
```

Adjust the app path if it is installed elsewhere. In a source checkout, build
with `sh scripts/build.sh -c release` and use `.build/release/ForgetfulChatConfig`.
The GUI app must be closed for CLI import; reopen it after success. Export reads
saved settings; save pending GUI edits before quitting if you want to keep them.
The CLI refuses import while the GUI is running. It never starts local services,
contacts providers, probes models or sends paid test requests.

An agent should first read `--help`, export existing settings (or generate a
credential-free template for a new user), and inspect the resulting JSON locally.
Determine installed services and models from the user's environment and supplied
instructions. Change endpoints/model IDs to match those services. Do not assume
bundled loopback profiles describe services installed on another machine. Ask for
any required credentials through the user's normal private mechanism; do not put
secrets in chat, shell arguments, logs or shared artifacts. Validate the edited
file, then import it when the app is closed. Keep only an explicitly requested
backup/export; never collect conversation content.

The generated template is the machine-readable field reference for the installed
version. JSON uses `schemaVersion: 1`. Collections are `providers` for LLMs,
`imageProvider` plus `additionalImageProviders` for images, and `audioProviders`
with `kind: "tts"` or `"stt"` for speech. Keep profile UUIDs unique within their
collection. Default IDs must reference configured profiles of the proper kind.
`null` clears optional values; empty collections remove providers. Missing optional
keys receive documented app defaults; unknown keys are ignored, so use exact names
from the template. Unsupported schemas and invalid types, bounds, references,
endpoints and headers are rejected before any replacement.

Examples of targeted edits after loading the template in Python:

```python
import json
from pathlib import Path

path = Path("settings.json")
settings = json.loads(path.read_text())
chat = settings["providers"][0]
chat["baseURL"] = "http://127.0.0.1:8000/v1"
chat["models"][0]["id"] = "my-installed-model"
chat["models"][0]["name"] = "My installed model"
chat["selectedModelID"] = "my-installed-model"
settings["completionBeepEnabled"] = True
settings["completionBeepAfterSeconds"] = 60
path.write_text(json.dumps(settings, indent=2))
```

LLM profiles all use the same editor. Local Qwen is an ordinary saved profile;
different values come from presets, prior edits or model-specific overrides,
not a separate settings model. The explanatory limit text is collapsed by default
for every profile. Selecting the same inference model does not replace a profile's
transport, prompt, token settings or overrides. Image generation has its own list
section, separate from LLM and audio profiles.

Completion sound defaults to enabled after 60 seconds, configurable from 1 to
86400 seconds. It is a quiet 100 ms tone, once after a successful logical task,
including a full serial image batch. Queue waiting is excluded. Failures, Stop,
deleted tasks and stale completions do not beep. Current committed sound settings
apply when the task completes. The sound has no notification, recording or disk
file. Actual audibility depends on macOS output volume/device and mute state.

The normal settings file is
`~/Library/Application Support/ForgetfulChat/config.json` (0600; directory 0700).
Fresh installs get local presets. Existing saved settings load exactly, so import
and deliberate deletion do not resurrect presets on restart. Prefer the CLI over
direct editing: it uses the same validation and atomic repository as the GUI.
`--config-dir DIRECTORY` redirects the CLI repository for isolated tests; the
parent directory must exist. Invalid existing JSON requires external repair before
normal writes; importing does not bypass the repository's recovery protection.
Exports/imports are limited to the app's 1 MiB settings cap, reject nonregular
inputs and final symlinks, and exports replace a file atomically with mode 0600.


Additional controls: `imageBatchLimit` (1–99, default99) is sent to the model on
each image-capable request and captured in its schema/validator. Each TTS profile
has `sentencesPerChunk` (1–8, default2), `voicesPath` (default `audio/voices`) and
`availableVoices` (explicitly discovered identifiers). Discover Voices keeps the
profile's `voice` unchanged; selecting a voice remains explicit. Discovery is a
bounded GET only, never automatic or a paid synthesis test. Manual voice entry
remains available for providers without this extension. Custom prompt text is not
overwritten; the runtime image-count setting takes precedence over stale limits.


Whole-reply Speak can follow a still-generating reply and wait for appended text.
Opening Settings preserves current speech; a Stop Audio control remains available
there. Settings changes apply to future audio workflows. The numeric speech speed
field is a multiplier:1.0 is normal and1.01 is1% faster. Sentences per request remains
a1–8 integer, now edited directly as a number. These controls preserve existing
profile values and require Save as before.


Saved discovered TTS voices also appear in the chat's Voice picker beside Dictate
and Voice Mode. Default keeps the saved voice; a chat choice lasts only for that
session and provider and affects future speech. It does not change exported
Settings or interrupt current speech. No discovered list means no chat picker.


Clear Settings (before Import/Export) resets the entire draft to defaults with no
providers. Clear and Import take effect only when you click Save; Cancel discards
them. Export can save the visible draft to an explicitly chosen file independently.
Reply speech has Pause/Resume and Stop controls under the owning message. Explicit
speech requests one bounded chunk ahead during playback to reduce request gaps;
provider-generated pauses within a chunk are unchanged.


### Temperature, thinking and Voice Mode listening

Provider `parameters.temperature` defaults to 1; blank/null also resolves to 1.
`modelOverrides[modelID].temperature` inherits or overrides it. Existing advanced
extra JSON precedence and `omittedParameterNames: ["temperature"]` remain available
for APIs that reject temperature.

Provider `parameters.thinking` and model `modelOverrides[modelID].thinking` use
`{"format":"reasoningEffort","levels":["off","low","medium","high"],"level":"medium"}`.
Use only levels supported by the actual model/server; Off sends `none` for this
format. `chatTemplate` and `enableThinking` use only `off`/`on` and send a boolean,
inside `chat_template_kwargs` or at the top level respectively. Missing/automatic
declarations use explicit `models[].reportedThinking` from Discover Models, with
no model-name guesses. If absent, add the supported list manually in that model's
options. The editor shows its source and provides Add Level, editable native names,
remove controls, API format and default. At most 32 unique names, 1–64 UTF-8 bytes,
without surrounding whitespace/control characters. A model declaration replaces
the whole provider declaration; legacy explicit provider lists remain inherited.
The label-free bottom-right chat picker shows the concrete level and immediately persists its selection as that
provider/model's default. It is disabled while Settings has a draft; Save/Cancel
still controls edits made in Settings. Captured requests retain their old choices.

STT `voiceSilenceSeconds` is 0.5–10 seconds, default 2 (also for older profiles).
Voice Mode waits this quiet interval after detected speech before submitting;
Finish Utterance sends sooner. Microphone Mute discards pending captured/recognized
input and prevents recording until Unmute; admitted requests and spoken output
continue. Pause/Resume controls spoken output separately. Stop ends the audio loop.
The 120-second capture limit and RAM-only audio policy remain in force.


`reasoningEffortWithSwitch` sends the native effort and template enable=true;
off sends template enable=false without an effort alias. Existing explicit binary
lists remain unchanged. Supported raw JSON values, optional `defaultLevel`, then
medium/on/first non-off determine the concrete fallback. An omitted wire control
hides its picker. Every model row shows Temperature outside collapsed options;
unconfigured values default to 1, existing provider/model values stay effective,
and clearing this field sets a model override of 1. All disclosure headings respond
to clicks anywhere on their row, including their text.

Read Replies is a RAM-only per-chat mode: type or explicitly Dictate and Send;
only LLM output is voiced. Enabling mid-generation reads the current answer from
the beginning, honoring Speak thoughts. It continues on future replies without
starting the microphone. Stop or leaving the chat turns it off; Settings preserves it.

Voice Mode's own button is its single bottom-row stop. Mute, Finish Utterance and
Pause/Resume sit beside it before the voice selector. Reading outside Voice Mode
retains a separate Stop Audio control. All app icon help uses refresh-stable
native tracking with a transient, nonactivating bubble.

`speakThoughts` is a global saved Boolean (default false for older files). The
chat checkbox saves it immediately across chats and launches. Settings drafts
disable this checkbox; failed writes keep the previous choice. No speech text
or conversation content is saved with the preference.
