---
name: provider-configuration
description: Configure ForgetfulChat chat, image and speech providers using its bundled CLI and model metadata; research unsupported declarations and verify a fresh or existing setup without collecting chats.
---

# Configure ForgetfulChat reliably

Use this guide when asked to configure ForgetfulChat. Produce a validated settings
file for the user's actual services, import it into the authorized destination,
and state exactly what was tested. Do not equate JSON validation with a working
provider. No app account is needed. No inference server or model is bundled.

To install this portable file as an agent skill, place it in a folder named
`provider-configuration` as `SKILL.md`; no extra dependency is required.

## 1. Find the app and choose the destination

Locate the application the user will actually run. Prefer its bundled helper,
not an older helper elsewhere on PATH. Examples below use zsh/bash:

```sh
FC_APP="/Applications/ForgetfulChat.app" # replace if the bundle is elsewhere
FC_CLI="$FC_APP/Contents/MacOS/ForgetfulChatConfig"
"$FC_CLI" --help
FC_WORK=$(mktemp -d)
chmod 700 "$FC_WORK"
"$FC_CLI" template "$FC_WORK/settings.json"
```

A source checkout uses `sh scripts/build.sh -c release` and
`.build/release/ForgetfulChatConfig`. Record the app build label from
`Contents/Info.plist` (`FCBuildLabel`). Do not configure one copy and test another.

- **Existing installation:** export saved settings to a private file, then edit
  that export. Do not start with the example and overwrite existing profiles.
  `"$FC_CLI" export "$FC_WORK/before.json"` includes credentials; never print it.
- **From zero:** use `template`, or the adjacent `settings.example.json`. Both
  contain examples, not proof of installed services. Replace/delete every example
  endpoint/model that was not verified. Do not ship example.invalid addresses.
- **Rehearsal/test:** use `--config-dir "$FC_WORK/config"` for every import/export.
  The parent must exist. This changes only the disposable repository. GUI testing
  also needs a disposable HOME/CFFIXED_USER_HOME; CLI `--config-dir` does not
  redirect an already running GUI. Never repurpose the shell's HOME variable.

Normal storage is `~/Library/Application Support/ForgetfulChat/config.json`.
Import replaces the whole configuration and requires every ForgetfulChat GUI
instance to be closed. Preserve a private user-requested backup for a real
replacement. If the task is only a rehearsal, never import into normal storage.
Do not quit another running app instance with unsaved conversations on your own.

## 2. Inventory the actual services before editing

Use the user's supplied endpoints or read-only local process/listening-port
inspection. Do not start/restart/update/unload a service or download models just
to make an example work. Test loopback services from the current Mac; do not
assume a historical port or model ID still exists. Do not enumerate remote hosts.

For each requested role record endpoint, API dialect, auth mode, exact model ID,
metadata source and whether actual inference was tested. Keep URLs with keys,
auth headers and private paths out of shared notes. Credentials go through the
user's private mechanism into a 0600 file, not shell arguments or chat.

A bounded metadata probe, replacing the example URL with a verified local URL:

```python
import json, urllib.request
url = "http://127.0.0.1:1235/v1/models"
with urllib.request.urlopen(url, timeout=5) as response:
    data = response.read(1024 * 1024 + 1)
if len(data) > 1024 * 1024:
    raise ValueError("Model list exceeds 1 MiB")
models = json.loads(data)["data"]
# Inspect locally; do not print secret-bearing provider configuration.
```

Use the configured auth/headers if needed; do not forward them to a different
origin. A 401/403 means obtain legitimate access or leave that optional metadata
unavailable. Never bypass dashboard login, scrape cookies, or guess admin keys.
A model list is GET-only; generation tests are separate, potentially billable
requests. If inference is not authorized, stop at metadata and mark inference
untested. If the server is busy/409, serialize tests and stop repeated attempts.

Classify models from declared `model_type`/capabilities: `llm`/`vlm` are chat,
`audio_tts` is speech, and transcription/embedding/reranker models are not chat
models merely because they appear in the same list. Never guess role from name
alone when the API gives no role. Ask or consult the server's official docs.

## 3. Build the settings file with exact identities

Read `--help` and the generated JSON before editing. Schema is `schemaVersion: 1`.
Use a JSON parser, not search-and-replace. Keep all existing settings outside the
requested scope. Unknown JSON keys are ignored, so spelling mistakes can appear
to validate: require a post-import export comparison in step 6.

| Role | Collection | Essential fields | Default reference |
|---|---|---|---|
| Chat | `providers` | UUID `id`, name, baseURL, paths, auth, models, selectedModelID, parameters, modelOverrides | `defaultChatProviderID` |
| Images | `imageProvider` + `additionalImageProviders` | UUID, API format, baseURL, imagePath, modelID, dimensions, responseFormat, auth | `defaultImageProviderID` |
| Speech | `audioProviders`, `kind: "tts"` | UUID, baseURL, path, modelID, optional voice, response format, speed, auth | `defaultTTSProviderID` |
| Transcription | `audioProviders`, `kind: "stt"` | UUID, baseURL, path, modelID, optional language, auth | `defaultSTTProviderID` |

Generate UUIDs using `uuid.uuid4()`. Never reuse a copied profile's UUID. Every
selectedModelID must match a model in that profile's models array. Keep model ID
and modelOverrides dictionary keys identical, including case/suffixes. Defaults
must reference an existing profile of the appropriate kind. Remove stale default
references if a role is intentionally absent. Import does not merge or resurrect
missing presets. Empty collections deliberately remove those profiles.

Retain objects/keys from the generated template. In particular a model row needs
`id`, `name`, `chat`, `vision`, `imageGeneration`, and `isManual`; use `unknown`
for an unreported capability. Merely supplying an id/name is not a complete row.
For a model added manually set `isManual: true`; API-discovered entries use false.

Base URL includes the service's API root, e.g. `http://127.0.0.1:1235/v1`;
chat/models paths are relative `chat/completions` and `models`, not full URLs.
Do not append `/v1` twice. Stable Diffusion uses `apiFormat: "stableDiffusion"`
and its native `sdapi/v1/txt2img` path; ordinary image APIs use `openAI` and
`images/generations`. These are examples: verify the actual service's dialect.
Use auth.mode `none`, `bearer` or `header`; headerName/secret come from the service.

Choose TTS response format supported by the endpoint (mp3/wav/aac/flac), a real
voice if required, and speed in0.25–4. A nullable STT language lets the provider
detect it. Voice discovery is explicit GET, default path `audio/voices`; a 404
means use a documented manual voice, not a fictional discovered list. Configure
Dictate/Voice Mode only for a verified transcription service; no microphone test
is implied by permission to edit settings.

### Complete audio-profile builder for an empty audioProviders list

The template may have `audioProviders: []`; do not invent key names or assume
an empty list describes the full schema. This builder supplies the complete
current TTS/STT object. Fill its arguments with VERIFIED service values:

```python
import uuid

def audio_profile(kind, base_url, model_id, voice=None):
    """Build a complete typed profile; call only with verified kind, endpoint, model and voice."""
    assert kind in ("tts", "stt")
    profile = {
        "id": str(uuid.uuid4()).upper(), "name": "Local " + kind.upper(),
        "kind": kind, "baseURL": base_url,
        "path": "audio/speech" if kind == "tts" else "audio/transcriptions",
        "auth": {"mode": "none", "headerName": "Authorization", "secret": ""},
        "customHeaders": [], "modelID": model_id,
        "voicesPath": "audio/voices", "voicesIncludeModel": False, "availableVoices": [],
        "sentencesPerChunk": 2, "voiceSilenceSeconds": 2, "speed": 1,
        "responseFormat": "mp3" if kind == "tts" else "json",
        "firstByteTimeoutSeconds": 120, "idleTimeoutSeconds": 60,
        "totalTimeoutSeconds": 300
    }
    if voice is not None:
        profile["voice"] = voice
    return profile

# After discovery, use the actual values held in these variables, not placeholders:
# tts = audio_profile("tts", verified_base_url, verified_tts_model, verified_voice)
# stt = audio_profile("stt", verified_base_url, verified_stt_model)
# settings["audioProviders"] = [tts, stt]
# settings["defaultTTSProviderID"] = tts["id"]
# settings["defaultSTTProviderID"] = stt["id"]
```

If the voice API requires a `model` query parameter (oMLX does), enable
**Include model in voice discovery (oMLX)** or set `voicesIncludeModel: true`.
Keep `voicesPath` query-free. **Discover Voices** now requests the exact profile's
model and saves its own returned list; repeat separately for every TTS model.
A bounded manual metadata GET is also acceptable for initial setup. Copy only
verified voice IDs into `voice`/`availableVoices`, never another model's list.
Changing a profile's model or endpoint in Settings clears its saved voice/list;
discover again before saving. To offer several models from one provider, make a
separate audio profile for each exact model (Make a Copy), retaining the endpoint
and giving the profiles useful names. The chat menu displays profile and model.


## 4. Import metadata; keep capacity, defaults and overrides distinct

Fetch Models carries API metadata into models added from its catalog and refreshes
metadata on selected models. Save persists it; Cancel discards it. It does not
replace the curated list. The model gear displays missing fields as Not reported.

- **Context capacity:** `models[].reportedContextWindow`, from explicit
  max_model_len/context_length/context_window/max_context_length/
  max_context_window. If `top_provider.context_length` is also present, use the
  smaller valid limit. Never treat a server's default max_tokens as context size.
- **Maximum output:** `reportedMaxOutputTokens`, from explicit max_output_tokens/
  max_completion_tokens, including top_provider.max_completion_tokens. This is
  different from a chosen generation budget.
- **Thinking:** `reportedThinking` only when an explicit supported level list
  and wire format are provided. See step 5 when missing. A boolean saying
  "reasoning supported" is not a level list.
- **Sampling:** `reportedTemperature` and `reportedTopP` from valid numeric
  default_parameters values, plus `supportedParameters` names if returned.
  They are informational. Use Reported Sampling Defaults in the model gear
  explicitly, or set overrides deliberately; Fetch never overwrites user choices.
- **Capabilities:** explicit flags, model_type, and architecture input/output
  modalities. Advisory only; they do not prove an actual vision/tool request works.

When configuring through JSON, copy only validated metadata that was actually
reported. Do not fabricate `reportedThinking` from a model name or card: researched
manual settings belong in `modelOverrides[modelID].thinking`, with source notes.
The current oMLX public list may expose context/model_type but no thinking levels
or sampling/output defaults. Optional protected metadata returning401 is not a
reason to invent the missing values.

`parameters.contextWindowTokens` or model override contextWindowTokens is a
chosen budget; leave blank to use the API capacity or choose a smaller safe value.
Generation limits use outputLimitName `max_tokens` or `max_completion_tokens`
and positive outputLimitValue. Keep output under reported capacity and reserve
room for input/reasoning. A configured262144-token capacity is not proof that a
262144-token conversation fits the server's active memory/window policy.

Temperature defaults to1; topP/seed/stop/extraJSON are separate preferences. Raw
extra JSON has precedence according to the app contract, so inspect it before
claiming a typed value is effective. Do not put credentials in extra JSON.

## Image guidance and sampling steps

For EACH exact image profile/model, research the serving API's documented
parameters (official schema/OpenAPI or publisher documentation). Do not assume
all diffusion models accept guidance, or that every image API accepts steps.
Use metadata/documentation only while inference is prohibited. Do not generate
images to discover support. Record the exact wire key, allowed range, and chosen
value; distinguish a model recommendation from your own preference.

Settings → image profile → **Generation controls** exposes the support keys and
values. For native Stable Diffusion WebUI, `cfg_scale` and `steps` are supported
by the API; app bounds are guidance0–30 and steps1–100. Other APIs can explicitly
map verified guidance to `cfg_scale`, `guidance_scale` or `guidance`, and steps to
`steps` or `num_inference_steps` (app steps1–1000; obey any stricter server limit).
These names are choices, not a claim that the selected model accepts them.

Example IMAGE PROFILE FRAGMENT, only after confirming native SD support:

```json
{
  "generationControls": {"guidanceKey":"cfg_scale", "stepsKey":"steps"},
  "extraJSON": "{\"cfg_scale\":7,\"steps\":25}"
}
```

Merge into the existing complete image profile. Preserve unrelated raw JSON keys.
Values stay in `extraJSON`, so the chat, Settings and outgoing request share one
source. Never create competing duplicate wire keys. An explicit empty declaration
`"generationControls": {}` hides both chat fields. For only steps, declare only
`stepsKey` and omit `guidanceKey`. Remove unsupported parameter entries from
extraJSON too; hiding a field does not mean arbitrary raw JSON is stripped.

Legacy native SD shows API defaults guidance7 and steps25 if no raw override is
present; generic APIs have no guessed values. Existing manually configured raw
keys can supply legacy support. Newly enabling a generic control in Settings
starts an editable preference (guidance1 or steps25), NOT a discovered default:
replace it with your verified chosen value before Save. Unsupported controls stay
hidden beside the image provider in chat. Changing model, endpoint or API in
Settings clears previous control support/values; configure the new model explicitly.
Chat numeric edits require Return and save the selected profile's default for
future requests. Active/queued request snapshots retain their captured values.
Do not confuse generation guidance with the separate image-writing system prompts.

### mfluxible and Z-Image Turbo: use the effective endpoint

Read `GET /health` and the installed `/openapi.json` using authorized access before
choosing a protocol. The app supports **mfluxible native** (`apiFormat: "mflux"`).
Use the server root as baseURL, without `/v1`, and relative imagePath
`mfluxible/v1/images/generations`. It sends width/height in multiples of16, steps and `stream:false`,
and reads the bounded native final-image JSON response. It uses the model already
loaded by that server; verify health.model.name matches the profile label. Never
restart the server, download another model, or alter weights to match a profile.

For mfluxible0.9.3, the separate `/v1/images/generations` OpenAI route silently
ignores unknown fields including `steps`. A200 or a returned image does NOT prove
that a steps value took effect. Existing saved profiles are not rewritten. If an
existing Z-Image profile uses OpenAI format, change the API selector to mfluxible
native, check the root/path, then explicitly re-enable the supported Steps key.
Model/endpoint/API changes deliberately clear the old control declaration/values.

Verified Turbo fragment (merge into a complete image profile, preserve unrelated
connection/size/timeout fields):

```json
{
  "apiFormat": "mflux",
  "baseURL": "http://127.0.0.1:8420",
  "imagePath": "mfluxible/v1/images/generations",
  "modelID": "z-image-turbo",
  "generationControls": {"stepsKey":"steps"},
  "extraJSON": "{\"steps\":9}"
}
```

The current health model reports default_steps9 and supports_guidance:false.
Omit guidanceKey AND the guidance wire field: the native API rejects guidance on
this distilled model, even though its publisher's direct pipeline example uses
guidance_scale0. For a different model, consult its actual health flags before
enabling guidance. A missing flag means unknown, not false; research further.
Native bounds are steps1–200 and guidance0–30 (obey stricter model limits).
Only steps, guidance, seed and negative_prompt are accepted as native extraJSON;
streaming, input-image/mask paths and provider-side save options are not exposed.
No automatic probing or model-name heuristic is added.

Sources: [mfluxible API](https://github.com/wesbiggs/mfluxible/blob/main/docs/api.md)
and [Z-Image Turbo publisher](https://huggingface.co/Tongyi-MAI/Z-Image-Turbo).

## 5. Research thinking levels when discovery cannot tell you

Do not stop at "API didn't return it" and do not invent a universal low/medium/high
catalog. Research the exact model revision AND serving engine/version:

1. Read the model's official model card/config/generation_config and chat-template
   documentation. Search the exact ID plus `reasoning_effort`, `enable_thinking`,
   `thinking levels`, or `chat_template`. Example web searches:
   `"Inkling-2-Mini" "reasoning_effort"` and
   `site:huggingface.co "Inkling-2-Mini" chat_template`.
2. If the local model folder is known legitimately, inspect only its config.json,
   generation_config.json and tokenizer_config.json locally. Look at the template
   conditions/options, not weight files. Example (never share personal paths):

   ```python
   import json
   from pathlib import Path
   model_dir = Path("/replace-with-verified-model-folder")
   for name in ("config.json", "generation_config.json", "tokenizer_config.json"):
       path = model_dir / name
       if path.is_file():
           obj = json.loads(path.read_text())
           # Inspect fields such as chat_template, reasoning_effort, enable_thinking,
           # and supported values. Do not dump the whole config into shared evidence.
   ```

3. Read the serving engine's official request schema and thinking adapter. A model
   template accepting numeric efforts does not prove the server forwards them.
   A server schema accepting arbitrary strings does not prove all strings work.
4. Record the URL/version or local-file fingerprint, exact accepted native values,
   wire key/location, default and Off behavior. If evidence remains insufficient,
   leave thinking unconfigured and tell the user which question/source is missing.
   Ask for service documentation or access if necessary; do not claim success.
5. If authorized, verify ONE small synthetic request per distinct wire mode,
   serialized, with a bounded token/time limit. Check both the actual request key
   and returned reasoning/content. A200 alone proves only acceptance, not that an
   effort changed behavior. Off can still return native reasoning; report that.

Manual declaration examples (only AFTER evidence establishes support):

```json
{
  "modelOverrides": {
    "EXACT_VERIFIED_MODEL_ID": {
      "extraJSON": "",
      "thinking": {
        "format": "reasoningEffort",
        "levels": ["off", "low", "high"],
        "defaultLevel": "low"
      }
    }
  }
}
```

This is the provider's `modelOverrides` fragment, not a whole settings file.
Every override needs `extraJSON` (empty string is valid); a thinking-only object
without it fails decoding. Preserve existing override fields and raw extras:

```python
provider.setdefault("modelOverrides", {})
override = provider["modelOverrides"].setdefault(exact_verified_model_id, {})
override.setdefault("extraJSON", "")
override["thinking"] = verified_thinking_declaration
```

Validate the complete candidate before making any request. For every configured
model, record a row with exact ID, source/template hash, native levels, wire
format, source default, chosen default and probe outcome. A quantized or renamed
ID may not be searchable online: trace its architecture and template using local
metadata, then corroborate with the original publisher's documentation. Shared
template hashes can establish that base/MTP variants use the same controls.
Do not confuse native `none` (which can mean minimal effort) with disabled
thinking; retain the exact native name unless the Off wire mapping is proven.


- `reasoningEffort`: native reasoning_effort; the app's `off` sends `"none"`.
  A provider supporting only numeric `"0"` is NOT equivalent to this Off mapping.
  Keep `"0"` as a native level when documented; do not relabel it as Off.
- `reasoningEffortWithSwitch`: effort plus template enable=true; Off sends
  chat_template_kwargs.enable_thinking=false without a made-up effort alias.
- `chatTemplate`: only off/on, sends chat_template_kwargs.enable_thinking.
- `enableThinking`: only off/on, sends a top-level enable_thinking boolean.

At most32 unique names, 1–64 UTF-8 bytes each, no controls or surrounding whitespace.
`none` from explicit API effort metadata normalizes to the app's off entry. Model
thinking replaces a provider declaration, not merges with it. Do not silently add
Off when the actual model cannot disable reasoning. Default/selected levels must
belong to the list. An omitted wire key in omittedParameterNames hides its control.

## 6. Validate, import and prove that the result survived

```sh
"$FC_CLI" validate "$FC_WORK/settings.json"
# GUI must be closed; choose ONE destination:
"$FC_CLI" --config-dir "$FC_WORK/config" import "$FC_WORK/settings.json" # rehearsal
# "$FC_CLI" import "$FC_WORK/settings.json"                         # authorized real setup
"$FC_CLI" --config-dir "$FC_WORK/config" export "$FC_WORK/roundtrip.json"
```

For a real setup omit --config-dir on BOTH import and export. Compare parsed JSON
with your intended effective settings; missing optional keys may be filled with
current defaults. Inspect the exported exact model IDs, default references,
overrides, paths and metadata. If a custom key vanished, fix its spelling/schema;
validation alone was insufficient. Check config0600 and support directory0700.
Do not report a real install changed when only a rehearsal directory was written.

Reopen the intended GUI using the correct app home. Click EACH configured profile,
check the displayed endpoint/model, create a chat and select the intended model.
The theme switch stays beside Settings on every screen. Discovery, row selection
and Save never send a generation request. If inference is authorized, send a short synthetic question using the candidate's
actual selected model, endpoint and effective settings. Do not add a thinking
key just for the test if it is absent from the candidate. A research probe with
extra parameters is separate evidence, not proof of this configuration.
For reasoning-capable models use a bounded but adequate output allowance, e.g.
1024 tokens and120 seconds for a short setup question: max_tokens also includes
reasoning on many servers, so a24-token cap can produce no answer. Check nonempty
completed answer, separate thoughts, second-turn context and Stop. If finish_reason
is length and content is empty, the smoke FAILED to complete: report it, increase
the test budget only within authorization, and verify a completed answer before
claiming successful chat setup. Never use private conversation content as a test fixture.

Report separately: configuration valid, roundtrip correct, GUI selection checked,
actual discovery checked, actual inference checked, thinking researched/verified,
and any unavailable service/field. Include build/OS and source links. Do not claim
physical microphone, voice quality, large-context stability or privacy acceptance
from a JSON/short-chat check. Remove disposable exports/homes/helpers on completion;
retain a requested backup privately. Settings exports include credentials; chats,
images, attachments and audio are never included in this settings-only format.
