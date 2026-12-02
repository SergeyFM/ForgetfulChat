# Provider API contract index

The normative provider configuration, request serialization, SSE, thought
parsing, model discovery, image and external-asset contracts are consolidated in
[ForgetfulChat SPEC §7](SPEC.md#7-provider-and-parsing-contracts). Current
context and generation behavior is in [SPEC §3](SPEC.md#3-workflows-and-request-state),
and the settings data model is in [SPEC §6](SPEC.md#6-data-contracts).

This file remains as the provider-contract entry point referenced by the project
instructions. It intentionally contains no second copy of the contract; update
SPEC §7 when provider behavior changes. Use the
[acceptance matrix](testing/acceptance.md) for expected checks and the dated
[development evidence](development/evidence/) for actual outcomes. Historical
authorization and UAT amendments are preserved in the
[approval archive](development/SPEC_APPROVAL_ARCHIVE.md); SPEC §12 summarizes
the current decisions. Historical endpoint observations are not current compatibility guarantees.


Voice discovery is a provider extension, not an assumption that every speech
endpoint supports listing. The default GET `/v1/audio/voices` is documented by
[Open TTS's Kokoro implementation](https://github.com/OpenTTSGroup/kokoro-open-tts#api-request-parameters);
its list API takes no synthesis body. ForgetfulChat permits a configurable relative
path and common bounded JSON list envelopes, preserving manual selection if the
provider does not implement it. This is a protocol reference, not live-provider
compatibility evidence.


Thinking adapters use the documented Chat Completions `reasoning_effort` field
([OpenAI reasoning guide](https://developers.openai.com/api/docs/guides/reasoning))
or a provider-supported `enable_thinking` boolean, including nested
`chat_template_kwargs`
([vLLM reasoning outputs](https://docs.vllm.ai/en/stable/features/reasoning_outputs/),
[oMLX request schema](https://github.com/jundot/omlx/blob/main/omlx/api/openai_models.py)).
Off is not interchangeable across these APIs; the app uses `none` for effort
and `false` for switches. `reasoningEffortWithSwitch` sends the native effort
plus template enable=true, or template enable=false without effort for off.
These adapters serialize a declared contract; a server may reject or ignore it.

Discover Models reads optional per-model extensions:
- `thinking`: an object with explicit supported `format`, `levels`, and optional
  `defaultLevel` (the persisted ThinkingSettings schema).
- Or `reasoning_effort_levels`: native string array (`none` normalizes to `off`),
  optional `default_reasoning_effort`, and optional `thinking_format` (defaults to
  `reasoningEffort`). Unknown formats, malformed/duplicate names or invalid defaults
  are ignored, retaining the model without claimed thinking capabilities.

These are optional extensions, not standard OpenAI model-list fields. The
[oMLX model-list schema](https://github.com/jundot/omlx/blob/main/omlx/api/openai_models.py)
does not expose such a list. When metadata is absent, configure the exact supported
names/wire format manually; the app does not infer them from model names. Manual
model/provider declarations override API metadata. Discovery refreshes metadata
without changing those declarations. The editor permits add/remove/rename,
including off when the actual server supports disabling thinking.
