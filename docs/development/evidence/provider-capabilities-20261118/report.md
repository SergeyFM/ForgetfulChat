# Provider-decided capabilities — 2026-11-18

Build0.1.0-uat.20261118.2; macOS26.7.1 (25G241), arm64.
Requirements R-03/R-07/R-10; cases STATE-02/API-03/IMG-01.

The prior image error was caused by the bundled Qwen profile's saved vision
unsupported flag. Capability flags now remain advisory metadata only, including
legacy overrides. No settings rewrite/reset is needed. All configured models
remain selectable in their original order; defaults use the selected or first
model. Discovery fallback and provider replacement use this policy too. The
serializer sends image_url data irrespective of vision flags; unsupported-model
errors come from the provider's existing sanitized error path. Missing model or
provider IDs, payload bounds, transport and numeric token-budget validation stay.
Obsolete unsupported-chat/vision error cases and the unused unknown-badge helper
were removed. Existing capability data remains Codable for compatibility.

Core414 tests/57 suites, gallery6/1, release build and packager exit0. Regressions
verify both chat/vision unsupported overrides allow serialization with exact
image data and allow store admission/selection. Initial compile exposed removal
of a model value also used for token limits; it was restored. An initial test
compared encoded JSON without allowing slash escapes; final test compares the
structured content value. Neither earlier attempt is counted as passing.

ZIP CRC, 10 payload hashes and fresh-extract strict signature pass.
SHA-256 `0988c2b224a7a44746d3c95fa8d1062dfb6d8812f5105058631b9532fed3fc58`. Ad-hoc signed UAT. No live provider requests, host
settings writes or real clipboard changes were made. Manual GUI/live model
interpretation and existing full privacy/macOS14/Intel/quarantine/notarization
gates remain open. Existing SDK/linker warnings remain.
