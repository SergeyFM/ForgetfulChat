# Code and workflow repair review

Author: SergeyFM with GPT-6.1 Sol through Codex. License: MIT.
Recorded: 2026-10-31T16:47:24+03:00

## Findings corrected

- Transport completed successful responses without the contract EOF event.
- Idle timing could sleep through an earlier deadline after first body arrival.
- Stream construction was inaccurately documented as lazy; the supported Error
  existential is now described without blaming an unsafe-cast crash on Swift.
- Asset fetch task cancellation did not terminate the URLSession/continuation.
- Tests assumed callback chunk boundaries, assumed header delivery before a
  first-byte timeout, used mock-scheme redirects with HTTP origin rules, and
  expected a 64 KiB error body despite a smaller request-level body cap.
- Original regeneration could rebuild using edited provider settings; removed
  providers could silently fall back. Captured request inputs are retained and
  material changes require explicit current-settings choice. Retry checks the
  same captured provenance.
- Capability overrides were ignored in serialization and model selection;
  provider replacement could retain an explicitly unsupported model.
- Valid JSON with invalid settings could load as network-usable configuration.
  Duplicate provider IDs now fail validation. Nonregular config files (including
  FIFOs) are refused without a blocking open; recovery preserves original bytes.
- Loading settings could interfere with a save in progress; it is now refused.
- User-provided numeric Chat titles could overflow the next automatic name;
  decimal string counting avoids a machine-integer conversion of those names.
- Removed temporary transport/test debug output and updated touched model docs.

## Verification

Before repair the transport suite failed with 10 recorded assertion issues.
After repair: scripts/test-core.sh on the staged tree passed 108 tests in 10
suites. Added focused boundary tests for replay/provenance, capability resolution,
invalid/FIFO config recovery, asset cancellation, huge numeric chat titles and
controlled deadline transitions. Original parser/serializer/store suites remain
included. These are core/component checks, not final application acceptance.

QwenBuilder support checks pass 43 tests, including concurrent ownership claims,
independence/overlap admission, native pre-tool guard registration, durable
handoffs and missing-report behavior. Installed native hook/context composition
was checked offline: parent and child receive full policy text below the 10,000
character spill limit, write ownership blocks are active, reports are durable
and no model API requests were made. See project-repair-2026-10-31.json and
workflow-native-2026-10-31.json for sanitized evidence and source hashes.

## Review limits and remaining work

This review covers the current implemented core, its tests and development
workflow. It does not prove the absence of every possible defect. No UI exists,
RequestCoordinator is still a protocol consumer to implement, budget reservations
are not yet wired to an executing coordinator, and full application privacy,
real-provider, integration and release acceptance remains pending. Existing
requirement definitions, weights and whole-feature statuses are preserved.

Two live workers were not competing at the end of the paused session. Their
partial results were delivered earlier; memory failures and a lossy fallback
summary made integration state unreliable. Portable handoffs and a fresh
checkpoint now provide the restart source of truth.

Native file-tool writes enforce leases. Arbitrary shell execution is not an OS
sandbox; the prompts explicitly prohibit bypassing ownership there. Interface
probe and verification reports still require honest evidence and parent review.
