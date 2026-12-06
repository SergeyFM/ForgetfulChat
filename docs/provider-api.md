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

2026-12-04 Inkling 2 Mini observation: both local Mini variants returned native
`reasoning_content` with `reasoning_effort: "none"` (the configured Off request)
and with native `"0"`. Off requests do not suppress returned thoughts in the UI.
Clean native streams and multi-turn app checks returned single numeric answers;
the earlier experimental-workaround duplication was not reproduced. See the
[dated investigation](development/evidence/inkling-20261204/report.md) for the
tested build, long-prefill heartbeat checks and limitations. No model-specific
rewriting or server/model modification was introduced.


Model metadata additions (2026-12-05): recognized root/top_provider capacity
limits use their minimum valid value; model_type and architecture modalities are
advisory flags. The default_parameters temperature/top_p values and advertised
supported_parameters names are persisted as reported metadata; they never replace
user overrides during Fetch. Thinking levels still require an explicit list/wire
format: support for a reasoning parameter alone is insufficient.

Sources: [oMLX public model schema](https://github.com/jundot/omlx/blob/main/omlx/api/openai_models.py),
[OpenRouter model metadata](https://openrouter.ai/docs/api/api-reference/models/get-models).
Local server output is checked separately from these upstream references. The
installed local oMLX list reports Inkling context262144 and model_type vlm; its
optional protected metadata needs legitimate authentication. Missing levels are
not guessed, and the app does not automatically scan admin endpoints.

Model-specific voice extensions can opt into `voicesIncludeModel: true` to add
one encoded `model` query parameter to the explicit GET. This is required by the
locally checked oMLX 0.8.4 voice endpoint; false retains query-free behavior.
Lists belong to each exact audio profile/model; changing model or endpoint in the
editor clears old voices. No automatic discovery or synthesis is triggered.

Image profile generationControls declares verified guidance/step wire keys. Values
remain in extraJSON and outgoing snapshots use the effective chat values, including
explicit native SD defaults. Native SD API fields are derived from
[its processing model](https://github.com/AUTOMATIC1111/stable-diffusion-webui/blob/master/modules/api/models.py).
Generic image APIs require explicit verified support; no model-name capability
heuristic or automatic generation probe is added.

Native mfluxible uses apiFormat `mflux`, root-relative
`mfluxible/v1/images/generations`, width/height, stream:false and a bounded
`{type:"image",data:"<base64>"}` final envelope. Native steps are1–200, guidance
is model-dependent, and per-attempt seeds are fresh while retry snapshots retain
exact inputs. Only steps/guidance/seed/negative_prompt are permitted extras.
The loaded server model determines generation; modelID is its descriptive label.
Check authorized health metadata to establish it. Existing saved profiles are
preserved; new Z-Image presets use the native endpoint. mfluxible0.9.3's separate
OpenAI route ignores steps, so a200 alone does not establish parameter support.
See [the server contract](https://github.com/wesbiggs/mfluxible/blob/main/docs/api.md).
