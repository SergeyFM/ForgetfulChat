// Limits.swift — numeric bounds from SPEC §§3.5 and 7,
// in one place so UI, serializer, services and tests share one source of truth.
import Foundation

enum Limits {
    // --- Provider configuration (API-01/02, R-10) ---
    static let nameMax = 80
    static let firstByteTimeoutRange = 5...120
    static let idleTimeoutRange = 5...300
    static let totalTimeoutRange = 30...1800
    static let defaultFirstByteTimeout = 30
    static let defaultIdleTimeout = 60
    static let defaultChatTotalTimeout = 300
    static let defaultImageTotalTimeout = 600
    static let maxStopStrings = 4
    static let extraJSONMaxBytes = 64 * 1024
    static let extraJSONMaxDepth = 8
    static let maxNativeFieldPaths = 8
    static let nativeFieldPathMaxDepth = 4
    static let maxMarkerPairs = 8
    static let markerMaxLength = 64

    // --- Requests and transport (SSE-*, API-05/06, R-04) ---
    static let requestBodyMaxBytes = 10 * 1024 * 1024      // encoded body
    static let sseEventMaxBytes = 1 * 1024 * 1024          // single SSE event
    static let answerTextMaxBytes = 8 * 1024 * 1024        // decoded answer text
    /// Derived chat SSE wire cap (not a spec literal): answerTextMaxBytes of
    /// decoded text expands through UTF-8/JSON escaping and SSE framing; 4×
    /// bounds the raw body while the 1 MiB/event and 8 MiB text limits stay
    /// the user-facing guarantees.
    static let chatSSEBodyMaxBytes = 32 * 1024 * 1024
    /// Derived image response wire cap: perAssetMaxBytes (32 MiB) decoded
    /// from b64_json is ~42.7 MiB of base64 plus JSON envelope overhead.
    static let imageResponseMaxBytes = 48 * 1024 * 1024
    /// Derived discovery cap: no spec literal; well above any model list
    /// with per-entry metadata while still bounded in RAM.
    static let discoveryBodyMaxBytes = 4 * 1024 * 1024
    /// Retained session payload budget across all four operation kinds
    /// (SPEC §3.5); in-flight buffers and decoded pixels reserve against it.
    static let sessionPayloadBudgetBytes = 256 * 1024 * 1024
    /// Per generated image / file / download RAM cap (SPEC §3.5).
    static let perAssetMaxBytes = 32 * 1024 * 1024
    static let errorBodyReadMaxBytes = 64 * 1024           // non-2xx body read
    static let errorDisplayMaxChars = 1024
    static let maxConcurrentOperations = 4
    static let cancelLocalCompletionSeconds = 2.0
    static let maxSameOriginAssetRedirects = 3

    // --- Attachments (R-09, ATT-*) ---
    static let maxAttachments = 10
    static let rawImageMaxBytes = 20 * 1024 * 1024
    static let totalAttachmentBytes = 40 * 1024 * 1024
    static let textAttachmentReadBytes = 512 * 1024
    static let binaryInlineMaxBytes = 1 * 1024 * 1024      // exact base64 block
    static let transformedImageMaxPixelSide = 2048
    static let transformedImageMaxPixels = 20_000_000      // decoded source pixels

    // --- Files / images from the model (R-07/08, FILE-*, IMG-*) ---
    static let fileCardDownloadMaxBytes = perAssetMaxBytes
    static let base64DecodeMaxBytes = perAssetMaxBytes
    static let generatedImageMaxPixels = 33_554_432        // e.g. 4096x4096*2
    static let maxCardFileNameChars = 128
    static let listMaxNesting = 4                          // markdown lists

    // --- Settings (CFG-*, R-12) ---
    static let settingsFileMaxBytes = 1 * 1024 * 1024      // SPEC §8: JSON size <= 1 MiB
    static let settingsSchemaVersion = 1

    // --- Display / input ---
    static let welcomeMinWidth: CGFloat = 800
    static let welcomeMinHeight: CGFloat = 500
    static let defaultWindowWidth: CGFloat = 1100
    static let defaultWindowHeight: CGFloat = 700
}

/// File-like URL / filename-fence suffix allowlist (SPEC.md §7).
enum FileSuffixes {
    static let allowed: Set<String> = [
        ".txt", ".md", ".json", ".csv", ".tsv", ".pdf", ".zip",
        ".png", ".jpg", ".jpeg", ".webp", ".gif", ".svg",
        ".html", ".css", ".js", ".py", ".swift"
    ]

    /// Suffix check excludes query/fragment; trailing sentence punctuation is
    /// trimmed by callers before invoking.
    static func isAllowed(_ path: String) -> Bool {
        let lower = path.lowercased()
        return allowed.contains { lower.hasSuffix($0) }
    }
}

/// Protected HTTP headers that custom headers may never override
/// (transport/body semantics must remain correct — SPEC.md §7).
enum ProtectedHeaders {
    static let names: Set<String> = [
        "host", "content-length", "connection", "transfer-encoding",
        "content-type", "user-agent"
    ]
}
