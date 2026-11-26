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
