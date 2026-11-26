# Configurable image counts, batch completion and TTS controls — 2026-11-24

Candidate **0.2.3-uat.20261124.1**, macOS26.7.1 (25G241) arm64,
Swift6.4 / SDK26.5 selected by project wrappers. Direct Codex implementation,
with earlier work/releases preserved and no personal settings inspected or changed.

## Implemented and bounded behavior

Maximum images per batch is a saved1–99 setting (default99) in Appearance &
Behavior. Every image-capable model request carries authoritative current-limit
metadata, a matching tool schema and a captured plan-validation limit. Known
old built-in numeric phrases resolve against this setting without rewriting
saved custom text. Earlier assistant assertions and stale prompt counts no longer
supply the app's limit. Explicitly request one ordered action for an entire set,
including distinct prompts. Retry/repair/image-template cloning preserve the
captured count when settings later change. Synthetic payload tests prove this;
no live model is claimed to obey every instruction or override its server limits.

PendingImageBatch now explicitly owns the original monotonic start and propagates
it across each new prompt turn. Ten different prompts produce one105-second
completion duration, not ten separate10-second durations. The completion tone
explicitly rewinds before playback, parses successfully as100 ms, and uses volume
0.5 (previously0.35). The original user's unheard event was not traced; this
strengthens batch timing and repeat playback without asserting that the older
per-chat timer always reset. OS output/device/mute and subjective audibility remain
outside this component proof. Existing success-only threshold/Stop rules remain.

TTS profiles add Sentences per speech request,1–8/default2. Grouping complete
sentences reduces network request boundaries, retaining exact text, existing byte
caps, paragraph flushes and bounded fallback splitting. Voice Mode emits its first
sentence early and groups subsequent sentences. This does not promise a measured
latency reduction or remove silence generated inside provider audio. No speculative
POSTs or extra audio-buffer reservations are added.

Discover Voices explicitly GETs a configured relative path (default audio/voices)
using captured auth/deadlines and the ephemeral transport. It takes no synthesis
body, rejects redirects, caps response at256 KiB and accepts common bare/voices/data
list envelopes with bounded identifiers (up to512,1–128 UTF-8 bytes). Successful
results change only draft choices; selected/manual voice remains, even when absent
from returned choices. Settings edits/navigation cancel or invalidate stale
results. Failure leaves previous choices/selection and manual input available.
The profile also persists voicesPath/availableVoices/sentencesPerChunk with legacy
defaults. No automatic discovery, preview fetch, real audio capture or file staging.

Voice-list GET is a provider extension: the endpoint shape is documented by
[Open TTS's Kokoro implementation](https://github.com/OpenTTSGroup/kokoro-open-tts#api-request-parameters).
This is a protocol reference, not a claim about the user's service compatibility.

## Actual verification

- Initial `sh scripts/build.sh -c release`: exit0 (`release-initial.log`). Final
  `python3 scripts/package_release.py --version 0.2.3-uat.20261124.1` rebuilt the
  final release sources and signed/validated app/CLI/ZIP: exit0 (`package.log`).
- Focused58 tests/6 suites: exit0 (`focused-58.log`). Final
  `sh scripts/test-core.sh`: exit0, **491 tests/72 isolated runs** (`core-491.log`).
  Coverage includes stale16 policy overridden in the actual payload; captured20
  remains admissible after setting2; ten different prompts share one105-second
  clock; grouping two sentences halves requests for the fixture while preserving
  source text and early Voice Mode output; authenticated GET/no body, bounded voice
  parsing, selected voice preserved; configuration ranges and100 ms tone parsing.
- Extended native driver compilation/mock-route validation: exit0 (`harness.log`).
- Exact packaged native GUI and process-filtered trace: exit0. Command:
  `python3 scripts/controls-smoke.py --trace --bundle <absolute packaged app>`.
  Artifacts: `gui/run-20261124T100651Z-49598/run.json` and
  `privacy/run-20261124T100615Z-49593-01/run.json`. PID49647;
  LaunchServices exact-bundle match; normal Quit. Editable limit99→20 and speech
  grouping control observed. One GET returned [M1,F1]; picker retained F1.
  Add/copy/Cancel plus existing speech Stop/late-response/selection checks pass.
  Cancel kept the original settings bytes unchanged. The fixture pins grouping1
  for the older audio harness's exact-first-sentence assertions; grouped2 behavior
  is independently covered by the production segmenter checks.
- Active-console user matched process user; Accessibility and event-posting allowed.
  Existing mic authorization was read, no physical capture started. Clipboard
  untouched, so no clipboard sentinel was needed. Temporary home retained only its
  original0600 settings file; zero new files/bytes and zero content-canary hits.
  No staged audio; home removed and mock port closed. Trace4297 app-attributed
  fs_usage rows; tracer stopped. Scoped evidence, not a full privacy/erasure proof.
- Fresh ditto extraction: strict/deep signature, both executable modes0755,
  extracted CLI help, ZIP CRC and all12 manifest hashes pass (`package.json`).
  ZIP SHA256: e37f4f7a72296a03f360d526b342b603fb6d303e284278d966b03e6b30e15590.

## Changed scope and remaining limits

Changed core modules: ConfigModels, AudioModels, ChatModels, ImageActionPlan,
ChatsStore, AudioProviderClient and RequestCoordinator. App modules: SettingsViews,
AudioSettingsView, AudioController and CompletionSound. Added FollowupControlsTests
and controls-smoke.py; pinned the shared synthetic audio fixture's grouping policy
for reproducibility. Specs/diagrams and existing canonical requirement evidence
are updated without changing approved requirement definitions/weights.

No implementation work remains for these four requests. Real provider-specific
voice endpoint compatibility, subjective gap/beep listening, full privacy/UI/IME,
physical microphone/Voice Mode, macOS14/Intel, quarantine and notarization remain
separate historical/operator gates. This is a local ad-hoc candidate, not a public
release. Large image batches remain subject to configured memory/per-asset limits.
