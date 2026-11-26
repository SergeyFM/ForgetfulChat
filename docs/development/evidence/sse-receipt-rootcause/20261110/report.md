# SSE receipt root-cause report — 2026-11-10

**Status: partial.** The recorded mock response is valid against the documented SSE contract, and the focused real-transport replay passed. This pass did not reproduce the GUI hang or establish a protocol mismatch; no product-code fix is justified by the available evidence.

## Client and mock framing

- `Sources/ForgetfulChat/Net/StreamTransport.swift:45-50,78-95` defines one response-header event followed by body-byte events and a terminal EOF/error; completion semantics belong to the request coordinator.
- `Sources/ForgetfulChat/Net/EphemeralTransport.swift:143-163,170-195,198-236` starts the POST, emits HTTP headers before bytes, and forwards successful body bytes under the configured cap.
- `Sources/ForgetfulChat/Core/SseParser.swift:25-50,53-63,72-89` frames LF/CRLF events at blank lines, parses complete UTF-8 lines, dispatches `data` fields, and recognizes `[DONE]`. EOF does not invent an incomplete event.
- `Sources/ForgetfulChat/State/RequestCoordinator.swift:480-493,557-573` stops on completion or EOF and only treats a terminal finish reason or `[DONE]` as successful completion.
- `scripts/privacy-mock-server.py:263-280` sends `Content-Type: text/event-stream`, `Cache-Control: no-store`, and a `Content-Length` for the complete non-slow response; it writes the joined body and closes the connection. The chunked branch at `:248-261` flushes each HTTP chunk and writes the terminating zero chunk. `:307-313` builds blank-line-delimited events, a `finish_reason: stop` event, and a final `[DONE]` event.

The mock fixture was reconstructed from `_frames` for `PRIVACY_CANARY_PRIV01_CHAT1` using loopback port `58389`. Actual output: **775 bytes**, SHA-256 `0554d5fd27e5c4194ab1f7992564197b52eca7907d1f77016153649e63b1aba3`, matching `docs/development/evidence/gui-smoke/20261110-131344-169622/mock.log`. Its delimiters, terminal markers, and HTTP response framing agree with `docs/provider-api.md:108-142`; that contract requires blank-line event boundaries and accepts `[DONE]` as sufficient completion. No specific mock/client contract mismatch was found.

## Focused offline check

Ran `sh scripts/test-core.sh --filter RealTransportHangTests/testCoordinatorCompletesAfterPriv01ShapedHTTP11Response`.

- **Actual exit: 0; passed** (check `20261110-173756-sh-647c9582`, 10.108 s).
- This test drives the production URLSession transport and `RequestCoordinator` through a loopback HTTP/1.1 response with mock-shaped PRIV-01 SSE frames; the reply marker was present in the test observer and the outcome completed with `stop`.
- The test currently reconstructs mock-shaped frames with a dynamic port; it does not replay the byte-identical 775-byte captured payload. The separate Python reconstruction above verified that payload's length and SHA-256. The focused test did not reproduce the reported hang.

## Fix and required checks

No production-code fix was made: the replay passed and the inspected framing matches the provider contract. The reported GUI run `20261110-131344-169622` remains failed (`driver.log`: `FAIL chat reply`); its mock log records HTTP 200 and the body digest above.

| Required check | Result |
|---|---|
| Focused offline replay (`RealTransportHangTests/testCoordinatorCompletesAfterPriv01ShapedHTTP11Response`) | **Exit 0, passed** |
| `sh scripts/test-core.sh` full suite | **Not run in this finish-up pass** |
| `sh scripts/build.sh -c release` | **Not run in this finish-up pass** |
| Final `python3 scripts/gui-smoke.py` | **Not run**; no fresh reply-marker observation or exit code |
| Primary app settings before/after size and SHA-256 | **Not measured**; byte-identity is unverified |

**Next concrete step:** build the release and rerun `python3 scripts/gui-smoke.py` once under the required exclusive desktop session and temporary app home, recording primary-settings size/SHA-256 before and after and the reply marker. If it still hangs, capture the actual client header/byte/EOF-or-error event sequence for that same run before changing framing or parser code; this evidence does not yet locate the failure.
