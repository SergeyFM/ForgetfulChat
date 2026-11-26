// StreamTransport.swift — ephemeral streaming HTTP transport contract
// (SPEC §5/§9, SPEC.md §7 "External assets", R-04/R-07/R-10).
//
// The request coordinator owns SSE finish/[DONE]/deadline semantics; the
// transport supplies one request at a time over a fresh ephemeral session:
// no shared URLCache, no cookies, no credential storage, no background
// tasks, no download-to-file APIs. Deadlines, the body byte budget and the
// redirect policy are enforced incrementally while receiving.
import Foundation

/// One request issued through the transport. `headers` is the fully merged
/// set (auth/custom already resolved and validated); the transport adds
/// nothing and overrides nothing.
public struct StreamRequest: Sendable {
    let url: URL
    /// "POST" for provider operations, "GET" for discovery.
    let method: String
    let headers: [String: String]
    /// Encoded body; nil for GET. Already within the request size limit.
    let body: Data?
    /// Seconds. Covers connect/TLS plus response headers (first-byte).
    let firstByteTimeout: Double
    /// Seconds. Reset by any received body byte, including heartbeats.
    let idleTimeout: Double
    /// Seconds. Monotonic total deadline; never reset by keepalive.
    let totalTimeout: Double
    /// Overall body wire-byte cap, enforced incrementally while receiving.
    /// For non-2xx responses the body is read up to
    /// min(this cap, Limits.errorBodyReadMaxBytes) and returned in
    /// `TransportError.http`.
    let maxBodyBytes: Int
    let redirectPolicy: RedirectPolicy
}

/// Redirect policy per request kind (SPEC.md §7).
enum RedirectPolicy: Sendable, Equatable {
    /// Provider operation POSTs: any redirect is rejected to avoid replaying
    /// a possibly billable body at another origin.
    case reject
    /// GETs (discovery, assets): at most N same-origin redirects;
    /// cross-origin, scheme downgrade or userinfo-bearing targets fail.
    case sameOriginMax(Int)
}

/// Incremental stream events, in order: exactly one `.headers`, then zero or
/// more `.bytes`, then `.eof`. `eof` is a plain end of HTTP body; successful
/// chat completion is decided by the coordinator from finish_reason/[DONE].
public enum StreamEvent: Sendable {
    case headers(status: Int, headers: [String: String])
    case bytes(Data)
    case eof
}

/// Terminal transport-level failures. Labels are stable and safe for display
/// (SPEC.md §7: no raw URLs/headers/bodies in error text); the `String`
/// payloads must be short stable category labels, not provider echoes.
enum TransportError: Error, Sendable {
    case firstByteTimeout
    case idleTimeout
    case totalTimeout
    /// Connection/TLS/socket category (e.g. "network-unreachable").
    case connection(String)
    /// Non-2xx response; `body` is already capped at the error-body budget.
    case http(status: Int, body: Data)
    /// Redirect outside the request's policy (POST replay / cross-origin).
    case redirectRejected
    /// Body exceeded `maxBodyBytes` while receiving; stream stops.
    case bodyTooLarge(Int)
    /// Caller cancellation; local completion within the 2 s window.
    case cancelled
}

/// Handle to one in-flight request (provided by the transport
/// implementation). `cancel()` is idempotent and safe to call from any
/// thread; it terminates `events` promptly (the 2 s local completion
/// deadline, Limits.cancelLocalCompletionSeconds, is the caller's check).
/// The consumer of `events` should stop iterating after any terminal signal.
public protocol StreamHandle: Sendable {
    /// Event stream: `.headers` → `.bytes`* → `.eof`, or a thrown
    /// `TransportError` as the terminal signal. The failure type is erased
    /// to `any Error`, matching the standard stream continuation initializer.
    /// Concrete failure types must not be bridged with unsafe casts; emitted
    /// errors are `TransportError` and consumers match them at the boundary.
    var events: AsyncThrowingStream<StreamEvent, any Error> { get }
    /// Thread-safe idempotent cancellation (see protocol docs).
    func cancel()
}

/// Ephemeral streaming transport (SPEC §5 "PrivateTransport"). One fresh
/// ephemeral-config session per `start`; the session is invalidated on the
/// terminal path. The deterministic mock in tests satisfies the same seam.
public protocol StreamTransport: Sendable {
    /// Begins immediately and buffers events until consumed. Callers own the
    /// handle and must cancel it when abandoning the operation.
    func start(_ request: StreamRequest) -> StreamHandle
}

// MARK: - External asset fetch (generated image URLs, explicit file Save)

/// One external asset GET (SPEC.md §7): separate ephemeral
/// unauthenticated session — never sends provider headers, cookies,
/// Authorization or Referer, and carries no chat data, including
/// same-origin assets. Only the URL's own query (e.g. signed URLs) is sent.
public struct AssetRequest: Sendable {
    /// http(s) only; must not contain userinfo (validated by the caller).
    let url: URL
    /// Decoded-or-wire byte cap, enforced incrementally before allocation
    /// completes. The caller passes the applicable limit (e.g.
    /// Limits.fileCardDownloadMaxBytes for Save).
    let maxBytes: Int
    /// Seconds. Total deadline for the whole fetch including redirects.
    let timeout: Double
    /// Same-origin redirect budget, ≤ Limits.maxSameOriginAssetRedirects.
    let maxRedirects: Int
}

/// Result of an asset fetch: bounded bytes plus response metadata.
/// `contentType` comes from the response headers, not from the filename.
public struct AssetResult: Sendable {
    let bytes: Data
    let contentType: String?
    let finalURL: URL
}

/// Shared by image generation (returned URLs) and explicit file Save.
public protocol AssetTransfer: Sendable {
    /// Fetches the asset; throws `TransportError` on policy/limit failure.
    func fetch(_ request: AssetRequest) async throws -> AssetResult
}
