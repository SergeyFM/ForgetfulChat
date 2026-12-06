# Luna checklist — 2026-12-05

| Evidence item | Outcome | Evidence / limitation |
|---|---|---|
| Fresh configuration template | Done | `.build/release/ForgetfulChatConfig template` exited 0 in private temporary directory |
| Local chat inventory | Done | oMLX 0.8.4 `/v1/models` HTTP 200; six `vlm` records |
| Image provider inventory | Done | Stable Diffusion `/sdapi/v1/sd-models` HTTP 200; OpenAI-style `/v1/models` HTTP 200 |
| TTS/STT inventory | Done | oMLX model types plus OpenAPI routes; voices GET HTTP 200 for TTS IDs |
| Candidate settings validation | Done | CLI exit 0 |
| Disposable import/export | Done | CLI exits 0; parsed candidate equals exported JSON exactly |
| Config privacy modes | Done | disposable directory 0700; config file 0600 |
| Thinking research | Done, configuration withheld | Official family cards and local engine version/API checked; exact `U-MLX` model revision not known; local oMLX 0.8.4 predates cited Off fix |
| Synthetic chat request | Attempted once | HTTP 200, effort key accepted, reasoning returned; 24-token cap ended response before answer (`finish_reason=length`) |
| Image generation | Not tested | Metadata only |
| TTS synthesis | Not tested | Metadata and voice names only |
| Transcription | Not tested | Metadata/routes only; no audio fixture sent |
| ForgetfulChat GUI selection | Not tested by this worker | Parent is exercising packaged GUI separately |
| Normal user settings | Not read or changed | All import/export used a fresh `--config-dir` |

## Commands and exits

- `uname -a`, `sw_vers`: exit 0.
- `/usr/sbin/lsof -nP -iTCP -sTCP:LISTEN`: exit 0.
- `.build/release/ForgetfulChatConfig --help`: exit 0.
- `.build/release/ForgetfulChatConfig template <private-temp>/settings.json`: exit 0.
- `.build/release/ForgetfulChatConfig validate <candidate>`: exit 0 on both final validations.
- `.build/release/ForgetfulChatConfig --config-dir <private-temp>/config import <candidate>`: exit 0 on both imports.
- `.build/release/ForgetfulChatConfig --config-dir <private-temp>/config export <private-temp>/roundtrip.json`: exit 0; final parsed equality true.
- One Python `urllib` POST to `http://127.0.0.1:1235/v1/chat/completions`: script exit 0, HTTP 200; response was truncated by the deliberate 24-token generation bound, so no complete answer.
