# ForgetfulChat0.2.8 — release verification, 2026-12-06

User authorizes local-model testing, fresh screenshots, all current documentation,
normal release packaging, the existing GitHub upload script and GUI release-file
publication. Target: SergeyFM/ForgetfulChat. Checked host: macOS26.7.1(25G241),
arm64, Swift6.4 with the repository's supported SDK wrapper.

## Compatibility result

Z-Image Turbo correctly has no adjustable guidance. The actual mfluxible0.9.3
health response identifies z-image-turbo, default_steps9, supports_guidance:false.
Its OpenAI route ignores unknown steps, while the native endpoint accepts them
and rejects guidance for this distilled model. [Contract evidence](z-image-contract.json)
records the actual schema and sanitized capabilities. Publisher/API sources:
[Z-Image Turbo](https://huggingface.co/Tongyi-MAI/Z-Image-Turbo),
[mfluxible API](https://github.com/wesbiggs/mfluxible/blob/main/docs/api.md).

Added explicit image apiFormat mflux, native root-relative endpoint,
nonstreaming bounded final-image decoding, width/height, steps1–200 and fresh
per-attempt seeds. Only supported bounded extras are accepted. Retry inputs stay
captured. New Z-Image presets use this native route; existing configurations,
including older /v1 roots, are preserved and do not gain duplicates. The setup
skill explains explicit conversion and capability research. The fresh Qwen preset
uses the exact ID returned by the current model API; no inference/model server is
bundled and saved user profiles are not rewritten.

## Actual local-model checks

Six production ChatsStore → RequestBuilder → RequestCoordinator → ephemeral
transport turns completed with the expected221 answer and separate thoughts:
Qwen3.8 base and MTP (xhigh), Inkling Mini base and MTP (high), Muse Glimmer (high),
Gemma4 (off template switch). Native request controls were asserted against the
independent Luna candidate. Durations9.48/10.04/7.46/28.48/19.54/24.92 seconds;
max_tokens1024. This verifies selected defaults and wire acceptance, not the
relative behavioral effect of every supported level or long-context stability.
[Results](local-chat-results.json), [actual test summary](local-chat-test.log).

Both Qwen3-TTS CustomVoice models synthesized the synthetic phrase into decodable
WAV in RAM (0.6B:2.56s/122924bytes;1.7B:2.16s/103724bytes). Whisper transcribed
“The blue butterfly is home.” No microphone or staged audio file was used.
Both model-scoped voice metadata lists matched9 saved entries.
[Speech results](local-speech-results.json), [test summary](local-speech-test.log).

## Actual native app and screenshots

The active console account launched an isolated0600 home and scratch signed
0.2.7-uat.20261206.5 bundle, PID71706. The preexisting user's app PID70269 was
left running, with its settings and UI untouched. Test traffic used a bounded
loopback observation relay to the actual local services; no server or model files
were changed. The relay journals only controls, hashes, sizes and status.

Inkling produced a titled70-word woodland story with native none effort selected
and separate thoughts. Generate Image on that reply completed through native
mfluxible at9 steps, no guidance,512×512 (22.19s). Stable Diffusion /imagine then
completed512×512 at20 steps/CFG6.5 (38.35s). The viewer opened and Escape closed it.
The header updated provider/model and conditional controls. Theme light/dark saved
and returned to light. Switched TTS0.6B→1.7B and selected ryan; the actual answer
reached Speaking, then Speech paused, then Stop returned idle. Fetch Models showed
9 actual records and6 selected chat models; the gear exposed actual reported
context and researched manual thinking names. Model-scoped voice discovery found9.
Native image Settings configuration, metadata and support visibility were checked
in the draft; Cancel discarded endpoint/control edits. Normal Quit succeeded.
[Native record](native-ui.json), [provider journal](gui-provider-events.jsonl).

Thirteen fresh original CUA JPEG captures cover chat, both real image services,
viewer, light/dark appearance, speech, model catalog/options and provider setup.
They contain only synthetic demonstration content, actual public model names and
loopback endpoints; no credentials or user conversation. Existing PNGs remain
historical. [Screenshot identities](screenshots.json).

Only config.json0600 exists in the isolated home; its settings values are unchanged
after the theme roundtrip and canceled draft. No microphone or clipboard operations occurred.
The trace filtered only test PID71706, starting after launch to avoid tracing the
preexisting user process; startup I/O is NOT claimed. [Trace scope](trace.json)
and sanitized process rows are retained. This is scoped evidence, not full R-12
acceptance or OS/provider erasure. Owned test app/relay/tracer/home are cleaned;
user services and the existing user app remain untouched.

## Regression and release

Full offline545 tests/78 isolated runs passed after native-envelope fixture
updates. Native-focused44/5 and memory/routing30/4 passed. Earlier failures were
an expected-retry-seed fixture error and old OpenAI envelopes/dimensions in tests
that now select the native preset; fixtures now reflect that protocol without
loosening production parsers or assertions. A syntax error in the first edited
fixture was corrected before the passing checks. Final fresh-preset focused58/4 and final release compilation passed (exits0).
The full run precedes the final exact default-ID adjustment; that adjustment and
legacy endpoint deduplication are covered by the final58/4 run.
The native image decoder, image memory overlap and resolution fixtures now all
use the correct format.

Normal0.2.8 is packaged with README.html, portable provider configuration skill,
sanitized settings example and all required notices. Immutable archive integrity,
fresh-extract signatures, modes and CLI validation are in package-validation.json.
Final exact-bundle native checks are in native-release.json. Public audit and the
upload script precede GitHub publication. The actual published tag, commit,
asset digests and URLs are recorded in [the publication receipt](publication.json).
The release ZIP remains the validated pre-publication snapshot; the receipt is
updated afterward without changing the shipped archive.

Remaining limits: physical microphone, every possible thinking level, subjective
voice quality, minimumOS runtime, Intel, quarantined-download/Gatekeeper recovery,
notarization and complete privacy/UI/IME matrices are not newly claimed. The app
is ad-hoc signed, not notarized; macOS/provider persistence is outside app control.
The configuration skill is updated from actual contract findings; no new Luna
rehearsal was requested or performed.

The first unpublished normal0.2.7 archive is preserved as an intermediate
validation artifact. A final audit added native16-pixel alignment validation so
mfluxible cannot silently floor requested dimensions. Final delivery is0.2.8;
its full regression and package/native records supersede the intermediate package.
No0.2.7 tag or GitHub release was published.
The final HTML embeds current guide/spec images and rewrites appendix setup links
to bundled files; supporting development references use explicit GitHub URLs,
so no misleading missing local-document links are shipped.
