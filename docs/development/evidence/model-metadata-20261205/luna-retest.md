# Independent retest after guide update

Date: 2026-12-05

## Verdict

Configuration from zero succeeded with the updated `docs/configuration.md` audio instructions. I started from a new CLI template in a new disposable directory, used the guide's complete `audio_profile` builder with verified values, validated and imported the candidate, then exported it. Parsed JSON equality was exact. This retest did not reuse the previous disposable roundtrip or its config directory; earlier `luna-*` artifacts remain unchanged.

The new builder was sufficient to create both TTS and STT objects without guessing fields. The candidate contains all builder fields, proper default references, the verified TTS voice IDs, and a manual `serena` selection because the service requires a `model` query for GET voice discovery while the app's generic discovery action cannot attach it. The candidate uses only loopback endpoints and contains no credentials or private paths.

## Build and environment

- OS: macOS 26.7.1, build 25G241, arm64 (`sw_vers`, `uname -a`, exit 0).
- CLI: `.build/release/ForgetfulChatConfig` from this source checkout. `--help` exited 0. No packaged GUI or app `FCBuildLabel` was accessed in this worker; no GUI was manipulated.
- Build command was not rerun for this retest; the parent reported the source release build complete before the prior rehearsal. The actual helper exercised was the current `.build/release/ForgetfulChatConfig`.

## From-zero configuration and roundtrip

- Created a fresh private temporary directory and `config` child, both mode 0700.
- `.build/release/ForgetfulChatConfig template <fresh-temp>/settings.json`: exit 0.
- Constructed [luna-retest-settings.example.json](luna-retest-settings.example.json) from that template. The selected chat model is `Inkling-2-Mini-U-MLX` at `http://127.0.0.1:1235/v1`, with `max_tokens` output limit 1024 and temperature 1.0. No thinking declaration or extra parameter is present.
- Chat records and image model records use the cached, bounded, read-only GET metadata collected during the first rehearsal in this same session. Audio uses the updated builder, the verified local model IDs, the metadata-returned voice list, and verified `/v1/audio/speech` and `/v1/audio/transcriptions` paths. TTS response format `wav` matches the local API's advertised request default; synthesis was not tested.
- `.build/release/ForgetfulChatConfig validate <candidate>`: exit 0 (`Settings valid.`).
- `.build/release/ForgetfulChatConfig --config-dir <fresh-temp>/config import <candidate>`: exit 0 (`Settings replaced.`).
- Matching `export`: exit 0. Parsed candidate/export equality: `true`, including both complete audio profiles and defaults. Disposable config file mode 0600; temporary directories mode 0700.

## One authorized synthetic chat smoke

One request was sent to the candidate's selected model and endpoint using its effective settings; no thinking parameter was added:

```json
{
  "model": "Inkling-2-Mini-U-MLX",
  "messages": [{"role": "user", "content": "Reply with exactly: setup-ok"}],
  "max_tokens": 1024,
  "temperature": 1.0
}
```

HTTP 200; `finish_reason` was `stop`; nonempty content was `setup-ok`. The response also contained a reasoning field and reported 52 reasoning tokens of 61 total completion tokens. This verifies one completed synthetic chat with the candidate's selected local chat profile and default model behavior. It does not compare reasoning levels or verify a user-selectable thinking control.

No other inference request was made in this retest. Image generation, TTS synthesis, transcription, microphone use, GUI profile selection, multi-turn context, Stop, large-context stability, voice quality, and privacy acceptance remain untested here.

## Thinking research and sources

API model discovery had no explicit thinking levels. Previously researched source evidence remains relevant: the [official Qwen3.8-27B card](https://huggingface.co/Qwen/Qwen3.8-27B) lists `xhigh`, `medium`, `low` and an `enable_thinking` switch; the [official Inkling 2 Mini guide](https://huggingface.co/blog/inkling2mini) documents `none`, `minimal`, `low`, `medium`, `high`, `xhigh`, `max`, plus numeric values; the local oMLX API schema accepts top-level `reasoning_effort` and `chat_template_kwargs`. The installed server version observed earlier in this same session was oMLX 0.8.4. The [oMLX 0.8.5 release notes](https://github.com/jundot/omlx/releases/tag/v0.8.5) document a later fix to `none/off` mapping. Exact upstream revisions for the local `U-MLX` variants remain unexposed by the public catalog, so no manual thinking metadata or override was added. The successful smoke used the model default and is not controlled thinking-level evidence.

## Cleanup and documentation check

The fresh temporary config directory and roundtrip export were removed after verification. Only the new `luna-retest.md` and `luna-retest-settings.example.json` evidence files were retained; earlier `luna-*` files were preserved. `python3 scripts/check_docs.py` passed after this report was written.
