# Luna configuration review — 2026-12-05 / 2026-12-06

Luna (gpt-6-luna) prepared `../model-metadata-20261205/luna-thinking-settings.example.json`
from a fresh isolated template, researched controls and reported inspecting only
local config/tokenizer/template metadata, not weights. It reported equal templates
within Qwen base/MTP and Inkling base/MTP. Fingerprints were not delivered before
the agent hit its usage limit, so this report does not claim independent local
revision fingerprint verification. Its completed file is preserved unchanged.

| Exact local model | Configured native choices | Adapter | Default |
|---|---|---|---|
| Qwen3.8-27B-U-MLX-8bit | off, low, medium, xhigh | effort + template switch | xhigh |
| Qwen3.8-27B-U-MLX-8bit-mtp | off, low, medium, xhigh | effort + template switch | xhigh |
| Inkling-2-Mini-U-MLX | none, minimal, low, medium, high, xhigh, max | native effort | high |
| Inkling-2-Mini-U-MLX-mtp | none, minimal, low, medium, high, xhigh, max | native effort | high |
| Muse-Glimmer-30B-Abliterated-MLX-q8 | off, low, medium, high | effort + template switch | high |
| gemma-4-31B-it-uncensored-heretic-mlx-vlm-8Bit | off, on | template switch | off |

Publisher corroboration checked online by root on December6:
[Qwen card](https://huggingface.co/Qwen/Qwen3.8-27B) lists low/medium/xhigh,
xhigh default. [Inkling publisher card](https://huggingface.co/thinkingmachines/Inkling-2-Mini)
and [launch guide](https://huggingface.co/blog/inkling2mini) describe the seven
native efforts, high default; minimum effort does not fully disable reasoning.
[Muse publisher card](https://huggingface.co/meta-models/Muse-Glimmer-30B)
describes reasoning strength. Muse switch mapping and Gemma binary controls here
rely on Luna's local-template report, not a completed server-behavior probe.

Luna separately reported successful model-scoped voice metadata GETs for both
Qwen3-TTS CustomVoice 0.6B/1.7B profiles, nine voices each, serena selected.
The candidate enables voicesIncludeModel for both; it includes Whisper STT too.
Root checked schema, isolated CLI import/export identity and all28 chat thinking
wire choices using the actual production request builder, with no network calls.

Luna initially omitted required extraJSON on thinking overrides; after correction
it reported a passing validation/import/export. Root independently repeated this.
The guide now contains a complete minimal override and a preserving Python builder.

Eight bounded live probes were planned, but no completed result artifact was
delivered. The agent hit its usage limit. Root made no live inference requests
in this task. On December6 the user prohibited further local-model use; none
were made afterward. Live behavior, all individual effort effects, physical audio,
TTS/STT inference and subjective voice quality remain unverified for this candidate.
Prior December5 live tests are historical evidence for the older configuration.
