# Independent provider setup rehearsal

Date: 2026-12-05

## Outcome

I configured a complete sanitized candidate from a fresh template using the shipped `docs/configuration.md` guide and the current `.build/release/ForgetfulChatConfig`. The candidate covers every locally advertised role: chat, two image providers, TTS, and transcription. It imports into a new disposable config directory and exports to parsed JSON identical to the candidate. The user's normal ForgetfulChat settings were not read or changed.

The shipped guide was sufficient to get through validation and roundtrip, but it does not provide a populated audio-provider example or the complete audio field schema. The generated template has an empty `audioProviders` list, so I had to rely on import defaults and inspect the local service's public OpenAPI metadata to learn the field names/defaults. This is a concrete missing setup step for users configuring TTS/STT from zero.

Thinking metadata was not returned by the models endpoint. I researched the public model cards and serving-engine API/version. The exact upstream family behavior is documented, but the installed model IDs include local `U-MLX` variants whose precise model revision/config provenance is not exposed by the public catalog. Also, the installed engine is oMLX 0.8.4; its later 0.8.5 release notes describe a fix for `reasoning_effort: none/off` behavior. I therefore left manual thinking declarations unset in the candidate rather than expose an Off choice whose wire behavior is not established for this exact installed model+engine pair.

## Local inventory (read-only)

- OS: macOS 26.7.1, build 25G241, arm64 (`sw_vers`, `uname -a`, exit 0).
- ForgetfulChat helper: `.build/release/ForgetfulChatConfig`; `--help` exited 0 and identifies the source-checkout CLI. Its usage states that it does not contact providers during template/validate. No packaged app or GUI was exercised by this subtask.
- oMLX: local app version 0.8.4 (`defaults read ... CFBundleShortVersionString`, exit 0); local `/openapi.json` returned HTTP 200 and version 0.8.4.
- `GET http://127.0.0.1:1235/v1/models`: HTTP 200, 9 records: 6 `vlm`, 2 `audio_tts`, 1 `audio_stt`. The `vlm` records explicitly reported `max_model_len`; the candidate copies those values to `reportedContextWindow`. No output limit, sampling defaults, or thinking levels were reported, so none were fabricated.
- The advertised TTS and STT routes were present in local OpenAPI metadata: `/v1/audio/speech` and `/v1/audio/transcriptions`. `GET /v1/audio/voices?model=Qwen3-TTS-12Hz-0.6B-CustomVoice-4bit` and the same request for the 1.7B ID returned HTTP 200 with named voices. The candidate uses the 0.6B model and verified `serena` voice. A GET without the required model query returned HTTP 400; no audio was sent.
- `GET http://127.0.0.1:8420/v1/models`: HTTP 200, one model, `z-image-turbo`.
- `GET http://127.0.0.1:1237/sdapi/v1/sd-models`: HTTP 200, one model, `CyberRealistic_FINAL_FP16`.
- A listener on 1238 had no reachable loopback service (`Connection refused`); it was not used. `/admin/api/models` returned HTTP 401; I did not try to access protected metadata or supply credentials.

These are metadata and endpoint-presence observations only. TTS synthesis, transcription, Stable Diffusion generation, and Z-Image generation were not invoked.

## Candidate validation and storage

- `ForgetfulChatConfig template <fresh-private-temp>/settings.json`: exit 0.
- `ForgetfulChatConfig validate docs/development/evidence/model-metadata-20261205/luna-settings.example.json`: exit 0 (`Settings valid.`).
- `ForgetfulChatConfig --config-dir <fresh-private-temp>/config import .../luna-settings.example.json`: exit 0 (`Settings replaced.`); config directory mode 0700, resulting config file mode 0600.
- Matching `export` followed by parsed JSON comparison: exact equality `true` after the exported full schema/defaults were copied into the candidate. A second validate/import/export cycle also exited 0 and remained exactly equal.
- The candidate includes only loopback endpoints, public/model catalog IDs, blank no-auth credentials, and generic template settings. It contains no credentials or private filesystem paths. It is not imported into the user's normal settings and is not evidence that the packaged GUI selected these profiles.

## One authorized synthetic chat request

After the parent authorized one bounded inference, I made exactly one non-streaming request to the local chat endpoint:

- Model: `Inkling-2-Mini-U-MLX` (listed by `/v1/models`).
- Synthetic user content: `Reply with exactly: setup-ok`.
- Effective wire field tested: top-level `reasoning_effort: "low"`; `max_tokens: 24`, temperature 0, 60-second timeout.
- HTTP 200; response included a reasoning field (92 characters) and reported 22 reasoning tokens. `finish_reason` was `length`, `content` was null, and no answer completed within the 24-token limit.

This proves that this request shape was accepted and that the response carried reasoning data. It does not prove that `low` changed reasoning behavior versus another level, and the synthetic answer did not complete. I did not retry, consistent with the one-request authorization and the guide's serialization/boundedness rule.

## Thinking research and limitations

- The official [Qwen3.8-27B model card](https://huggingface.co/Qwen/Qwen3.8-27B) declares `reasoning_effort` values `xhigh` (default), `medium`, and `low`; its template rejects other values and gates reasoning behind `enable_thinking`. This is a model-family source, not proof that each locally named `Qwen3.8-27B-U-MLX` file has the identical template revision.
- Thinking Machines' [official Inkling 2 Mini guide](https://huggingface.co/blog/inkling2mini) documents `reasoning_effort` levels `none`, `minimal`, `low`, `medium`, `high`, `xhigh`, and `max`, mapping to numeric template values (default high/0.9); numeric values 0.0–0.99 are also accepted by that template. The local `Inkling-2-Mini-U-MLX` ID does not disclose its exact upstream revision or embedded template.
- The local oMLX OpenAPI document showed top-level `reasoning_effort` and `chat_template_kwargs` fields; the one request above verified top-level `reasoning_effort: "low"` is accepted for the installed Inkling ID.
- The [oMLX 0.8.5 release notes](https://github.com/jundot/omlx/releases/tag/v0.8.5) document a subsequent fix so `reasoning_effort: "none"` and `"off"` turn thinking off instead of mapping to low. This Mac reports oMLX 0.8.4. Since the app's documented `reasoningEffort` Off mapping sends `none`, I did not claim reliable Off behavior on this installed engine.

No research source establishes that the local `U-MLX` variants have the exact public upstream templates, so research results are recorded but are not emitted as `reportedThinking` or active `modelOverrides` in the candidate.

## Independent guide assessment

I could configure and validate the user's advertised local providers from zero using this guide plus the CLI and the provider's unauthenticated metadata. The guide's strongest step was requiring import/export comparison: it exposed audio fields that validation accepted while import populated defaults. The guide would be more self-contained with one credential-free TTS/STT JSON example or a command to obtain the generated schema. The guide correctly kept me from guessing thinking support or treating API acceptance as proof of effort behavior.

The shipped guide's GUI selection checks remain unperformed here; the parent is testing the packaged GUI separately. No microphone, voice quality, image output, large-context stability, or privacy acceptance was tested.
