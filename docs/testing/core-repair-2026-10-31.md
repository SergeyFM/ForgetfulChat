# Core repair verification — 2026-10-31

Recorded: 2026-10-31T10:47:28.862468+03:00. Author: SergeyFM; repair performed through Codex.
Only synthetic fixtures were used. No provider API or credentials were required.

## Environment and exact commands

macOS 26.7.1 (25G241), arm64; SDK 27.0.
Toolchain: `Apple Swift version 6.4 (swiftlang-6.4.0.34.1 clang-2100.3.34.1); Target: arm64-apple-macosx26.0`. Swift language mode: 5; package tools version: 6.0.
`${SCRATCH}` means a disposable directory outside the project. Run commands
from the project root. The test script resolves the active toolchain via xcrun.

| Command | Exit | Wall time, seconds |
|---|---:|---:|
| `scripts/test-core.sh --scratch-path ${SCRATCH}` | 0 | 4.076 |
| `swift build --scratch-path ${SCRATCH}` | 0 | 2.295 |

**Result: 40 tests in four suites passed.** Debug core build passed. These are
focused module checks; no full application/GUI/privacy/end-to-end/release pass.

- [Test output](core-repair-2026-10-31-test.txt)
- [Build output](core-repair-2026-10-31-build.txt)
- [Environment, commands, timings and SHA-256 source snapshot](core-repair-2026-10-31.json)
- [Current behavior and implementation map](../SPEC.md#5-architecture-and-implementation-map) · [current provider contract](../provider-api.md)

## Expected and observed behavior

| Scope / related acceptance plans | Expected and observed |
|---|---|
| SSE framing (parts of SSE-01, SSE-02, SSE-05) | Standard colon fields, exact one-space handling, multiline events, split UTF-8 and CRLF, bare CR/BOM; every byte split and byte-at-a-time fixtures produce identical events. Oversized unterminated/unknown fields and invalid UTF-8 fail once; later data is ignored. Incomplete final events are discarded; EOF does not fabricate DONE. |
| SSE decoding (part of SSE-03/05) | Index zero only, sibling finish reason, empty-choice usage, malformed envelopes/huge or fractional indices and structured errors have the expected result, without integer-conversion traps. |
| Thought scanner (core portions of THOUGHT-01..06) | Exact separated text at every scalar split; nested/orphan/unclosed/prefix markers; literal custom delimiters and ordered overlaps; inline/fenced code; native alias priority; five modes, first-source auto selection and finish-time deduplication; newline-free output streams immediately. Duplicate/invalid configuration is rejected. |
| Configuration (core portions of API-01/02, CFG-01, THOUGHT-06) | Base path/port preserved; exact HTTP(S), traversal and duplicate suffix checks; loopback/explicit remote-HTTP policy; case-insensitive auth replacement; duplicate/protected/injected headers rejected; parameters/extra JSON and per-model overrides validated; old optional settings decode and new settings round-trip. |
| JSON and binary helpers | Numeric zero/one stay numbers, true/false stay Booleans, finite/scalar serialization and depth/size guards work, dotted paths reject empty keys, structured error priority is stable, base64 junk/oversize is rejected, text data URIs are accepted with an exact base64 flag. |

## Development failures and resolution

Initial source typechecking had compiler errors and the declared test directory
was absent. The six existing source files now compile and have real focused tests.
An initial XCTest harness could not compile because XCTest is absent from this
Command Line Tools installation. Tests were migrated to bundled Swift Testing.
Default Swift Build macro discovery passed in staging but failed in the actual
project, including with a fresh scratch directory; the native backend also could
not locate Testing. Explicitly supplying the selected toolchain's testing macro
directory passed. `scripts/test-core.sh` preserves that observed workaround with
no absolute installation path or downloaded dependency. Initial test assertion
migration errors were corrected before the passing run.
The default Swift Build backend emits a missing optional developer-framework
search-path warning here; it did not prevent the recorded build/test passes.

## Limits and next work

The existing six core files are repaired; the app entry point, SwiftUI, stores,
request serializer/coordinator, networking, settings repository and rendering
remain unfinished. Total response limits, finish-reason status policy, cancellation
races, actual persistence/privacy behavior, UI and packaging cannot be verified by
these tests. `JSONValue.number` uses Double precision. Raw provider error probing
still requires the future display sanitizer. No complete requirement is marked
verified; relevant product rows stay in progress, and R-16 now records actual
focused-test work. Repeat affected checks after code changes, and use the final
acceptance matrix when the corresponding app behavior exists.
