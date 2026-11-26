# Per-request image resolution — 2026-11-20

Candidate **0.1.0-uat.20261120.2** adds a provider default as `WIDTHxHEIGHT` or
Provider default, a width/height increment, and a maximum `WIDTHxHEIGHT`. Blank
or zero default input maps to Provider default. The Available image resolutions
field is removed. The app derives a chat override from one exact dimension pair
in the latest user message, ignores LLM-inferred pixel sizes, and applies the
selected profile's captured limits.

## Verification

- `sh scripts/test-core.sh --filter 'ConfigModelsTests|RequestBuilderTests|UniversalImageActionTests'`: exit 0; **42 tests in 3 suites passed**. The final log is `focused-tests-final.log`.
- The final unfiltered `sh scripts/test-core.sh` returned exit 0 but ended without a run summary: 421 completed tests and 56 passing suites, with four tests still marked started. It is retained as `full-core-final.log` and is not counted as a full-suite pass. The earlier pre-guard run is retained as `full-core-pre-guard-incomplete.log`.
- `sh scripts/build.sh -c release`: exit 0; see `release-build-final.log`.
- `python3 scripts/package_release.py --version 0.1.0-uat.20261120.2 --skip-build`: exit 0; see `package-final.log`.
- Archive verification: ZIP CRC passed, all 10 payload hashes matched, and the packaged app signature verified. Archive SHA-256: `11d184894232e49c3b149c33999e8efb8170a4b260bb4a18f6b9ac8de8019fbe`.
- Relay metadata parser compiled and its synthetic 1024×512 PNG-header check passed. `python3 scripts/check_docs.py` exited 0; it checked 18 requirements and 78 acceptance cases. See `docs-check.log`.

## Packaged GUI and live local models

The app ran as `fm.sergey.ForgetfulChat`, PID **45623**, from
`release/0.1.0-uat.20261120.2/ForgetfulChat.app`; `FCBuildLabel` was
`0.1.0-uat.20261120.2`. Runtime OS was macOS 26.7.1 build 25G241, arm64. The
active console account was UID 501. `swift scripts/privacy-driver.swift
preflight` reported `PASS GUI input permissions`.

The test used a mode-0600 synthetic settings file under a temporary app home,
with local Qwen, Z-Image Turbo and Stable Diffusion profiles routed through a
metadata-only loopback relay. The relay recorded request dimensions, selected
steps, HTTP results, and hashes; it did not record prompt text, credentials or
image bytes. The app displayed each successful result. No image was saved.

| Profile | Chat request | Image request | Returned PNG | Result |
|---|---|---|---|---|
| Z-Image Turbo | No explicit size | `size=512x512`, 9 steps | 512×512 | Passed |
| Z-Image Turbo | `1024x512` in latest user message | `size=1024x512`, 9 steps | 1024×512 | Passed |
| Stable Diffusion | No explicit size | `width=512`, `height=512`, 25 steps | 512×512 | Passed |
| Stable Diffusion | `1024x512` in latest user message | `width=1024`, `height=512`, 8 steps | 1024×512 | Passed |
| Stable Diffusion | “Square composition,” no pixel dimensions | `width=512`, `height=512`, 8 steps | 512×512 | Passed; an inferred 1024×1024 did not override the default |

The first Stable Diffusion explicit-size attempt used 25 steps and reached the
app's 120-second first-byte deadline. A retry with 8 steps in the synthetic
test profile completed at 1024×512. The shipped profile settings and the user's
settings were not changed. The first `.1` exploratory candidate demonstrated
that Qwen could infer 1024×1024 from “square composition”; `.2` enforces the
current-user-dimensions rule at dispatch.

Settings UI on the packaged app showed the default, increment and maximum
fields, with a `Provider default` placeholder and no Available image
resolutions field. Entering `0` and a blank value each returned the field to
the Provider default placeholder; the 512×512 synthetic default was restored
and saved. Additional JSON on the synthetic Stable Diffusion profile was set
to `{"steps":8}` only for the successful retry and final shape-word check.

The app was quit, the relay stopped, and the temporary app home removed. User
settings, clipboard contents and image-save locations were not used.

## Remaining scope

This is scoped UAT evidence, not completion of the full acceptance matrix. The
unfiltered test run lacks a final summary. Full privacy tracing, IME behavior,
macOS 14 runtime, Intel support and quarantined-download checks remain open.
The UAT bundle is ad-hoc signed and not notarized.

Artifacts in this directory: `provider-journal.jsonl`,
`synthetic-settings.json`, `focused-tests-final.log`, `full-core-final.log`,
`docs-check.log`, `release-build-final.log`, `package-final.log`, and retained
initial/incomplete attempt logs.
