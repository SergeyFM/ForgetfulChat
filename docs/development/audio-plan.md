# Audio release implementation plan

Status: implementation plan and sanitized local-provider observation, 2026-11-21.
This note records the new audio release direction and interfaces; it is not
implementation or acceptance evidence. The [specification](../SPEC.md), its §12
authorization ledger, and current behavior contract are being updated alongside
implementation while preserving the existing approval audit and canonical
requirement definitions.

## User-visible behavior

- TTS and STT providers are explicit selectable profiles alongside chat and
  image profiles. Their credentials and options live only in the existing
  settings file; a per-chat choice is session-only and falls back to the saved
  audio default only when that chat has no explicit override.
- Dictate records one bounded utterance, transcribes it with the selected STT
  profile, then appends the recognized text to the latest composer draft. It
  does not send automatically.
- Voice Mode records an utterance, transcribes it, sends through the selected
  chat provider, waits for the exact new assistant answer, speaks it with the
  selected TTS profile, then resumes listening. It does not queue audio turns
  behind an already active chat operation. Empty recognition does not send.
- Each rendered assistant Markdown block has its own speaker action; the
  thought disclosure is one separately speakable block. Each action passes the
  exact rendered block text and selected speaker voice to TTS. Streaming
  callback chunks are not treated as semantic blocks.
- Microphone recording and output playback are user-triggered. Audio and
  transcripts stay in RAM. The app does not invoke macOS dictation or speech
  recognition, create audio temp files, save generated audio, or log content.

## Sanitized local WebUI observation

Read the local authenticated WebUI audio configuration, model/voice catalogues,
and API schema on 2026-11-21. No raw configuration, credential, service URL,
private host, or route path is recorded here. No microphone recording was
started and no browser microphone permission was accepted.

- The configured TTS engine is OpenAI-compatible, with model `supertonic-3`
  (listed as a CPU model), voice `F1`, and punctuation splitting. The voice
  catalogue contains `F1`–`F5` and `M1`–`M5`.
- Two short synthetic speech requests through the WebUI TTS proxy completed
  with HTTP 200 and each returned 22,892 bytes labelled `audio/mpeg` for the
  `mp3` and `wav` response-format values, respectively. This describes the
  proxy responses only; it does not establish the direct upstream service's
  response behavior. The app must inspect actual returned audio bytes and
  decoded metadata instead of trusting a response-format preference or header.
- The configured STT engine is OpenAI-compatible, model
  `whisper-large-v3-turbo-asr-fp16`, with multipart file upload. The schema
  requires an audio file and permits an optional language. A transcription
  request was not executed; its runtime response shape remains unverified.
- The current WebUI exposes distinct `Voice Input` and `Voice mode` composer
  controls, plus `Read Aloud` on an assistant answer. The UI was observed
  read-only; its microphone capture and silence threshold were not exercised.

These are observations of the current local WebUI configuration, not general
OpenAI-compatible provider guarantees. The application should keep the request
model configurable and preserve provider-specific behavior as an explicit
profile concern.

## Existing architecture and proposed interfaces

`AppSettings` and `SettingsStore` own the Codable settings boundary and explicit
Save/Cancel transaction. `Chat`, `ComposerState` and `Message` are session-only
values in the core model. `MessagePart.answer` and `.thought` hold text; the
transcript renderer currently merges answer parts for display and parses them
into Markdown blocks. `AppShellModel` owns the stores and routes chat selection,
deletion, request cancellation and termination. `ChatDetailView` owns composer
controls; `MessageBubble` and `MarkdownBlockView` render answer, thought and
code/table blocks. `StreamTransport` supplies bounded ephemeral HTTP streaming,
and `MemoryBudget` accounts retained payloads and operation peaks.

The shared core audio contract is:

- `AudioProviderKind` is `.tts` or `.stt`.
- `AudioProviderConfig` captures stable identity, kind, display name, base URL,
  relative path, authentication, custom headers, model, optional voice,
  speed, optional language, response-format preference and bounded deadlines.
  `AppSettings` stores `audioProviders`, `defaultTTSProviderID`,
  `defaultSTTProviderID`, and resolved defaults.
- `AudioProviderClient(transport:budget:)` exposes
  `synthesize(text:provider:) async throws -> Data` and
  `transcribe(wav:provider:) async throws -> String` over the existing
  `StreamTransport`; the production transport remains ephemeral and bounded.
- `AudioLimits` is the shared settings/request bound. `MemoryBudget` exposes
  `reserveAudioOperation(bytes:)` with a 96 MiB per-reservation cap and matching
  release. The runtime separately reserves its capture and playback buffers.

`AudioController` in the app target is the `@MainActor` owner of microphone,
playback, published lifecycle and per-chat audio selection. Its public actions
should be small intent methods: start/stop Dictate, start/finish/stop Voice
Mode, speak one text block, stop the current chat's audio, and stop all audio
for session termination. Capture and playback seams should be injectable so
tests can deterministically drive permission, completion, cancellation and late
callback cases without opening hardware.

Dictate stores the target chat ID and appends recognized text to that chat's
current draft at completion; it never restores an older draft snapshot over
newer typing. Voice Mode captures chat ID, provider settings and chat-provider
selection per utterance; it must reject active-chat conflicts without queueing.
After sending, it correlates the newly completed assistant message by identity
and speaks only its exact answer text. Playback and capture are mutually
exclusive. Chat switch, chat deletion/message deletion, explicit Stop and
session termination invalidate the generation token and release every task,
reservation and audio buffer once.

For audio data, capture mono PCM16 WAV in RAM with no `AVAudioFile` or temp
path; hard-stop at 120 seconds and 16 MiB even if silence detection never
fires. The audio tap only copies bounded frames to owned memory; encoding and
provider work run away from the real-time callback. Before playback, inspect
decoded duration, sample rate and channel count; reject output longer than 120
seconds, above 48 kHz stereo, or above the decoded PCM bound, and reserve
conservatively up to 96 MiB for the decode/playback peak. Use
`AVAudioPlayer(data:)` only after these checks and keep the compressed response
within the 16 MiB response cap.

Silence-based utterance completion is appropriate for Voice Mode when its
endpointing is deterministic and bounded, with an explicit Finish utterance
control available. Permission denial, recovery mode, missing/invalid providers,
empty transcripts, provider errors, interrupted capture, size/deadline failures
and decode rejection must produce safe visible status. No failure may turn a
Dictate action into a send or a Voice Mode conflict into queued work.

## Planned source ownership

The runtime implementation slice is assigned to the app/runtime worker:

- `Sources/ForgetfulChatApp/AudioController.swift` — new RAM-only capture,
  playback, state transitions, audio selection and cancellation ownership.
- `Sources/ForgetfulChatApp/App.swift` — construct/inject the controller and
  stop it on chat switch, deletion, message deletion and termination; correlate
  Voice Mode sends with their resulting message identity.
- `Sources/ForgetfulChatApp/ChatDetailView.swift` — session-only per-chat TTS/
  STT selectors, Dictate and Voice Mode controls, explicit finish/stop and
  accessible state/error text.
- `Sources/ForgetfulChatApp/TranscriptViews.swift` — speaker action for each
  exact Markdown output block and the separate thought block.
- `Tests/ForgetfulChatTests/AudioControllerTests.swift` — new deterministic
  tests for lifecycle, cancellation/late completion, permission/provider
  failures, draft preservation, no-auto-send/no-queue, exact-answer playback,
  and resource release.

The coordinated core/settings work owns `ConfigModels.swift`, audio core client
and limits, `MemoryBudget.swift`, `SettingsViews.swift`, the microphone usage
description in app packaging, and any diagram/specification updates. Keep this
plan and those edits aligned at integration; do not duplicate their ownership.

## Evidence and release limits

Planned focused checks: core audio-client/provider tests and the app controller
suite through the project test wrapper, followed by a release build. GUI checks
must use the existing console account and a temporary app home with synthetic
settings/audio. Record the actual bundle, PID, build, OS, permission state,
operator actions and audio/privacy trace evidence. Privacy acceptance must show
that no recording or transcript is written by the app, while separately
reporting the OS microphone permission prompt and unavoidable OS/provider
retention limits. No implementation or release check has been run as part of
this plan note.
