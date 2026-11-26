// EphemeralTransportTests.swift — deterministic URLProtocol tests for private transport behavior.
import Foundation
import Testing
@testable import ForgetfulChat

/// Tests stream ordering, limits, deadlines, redirects, cancellation and asset privacy without live networking.
struct EphemeralTransportTests {
    /// Verifies headers, chunks and EOF arrive in the contract order.
    @Test func testEventOrderAndResponseHeaders() async throws {
        ScriptedURLProtocol.install(.init(
            headers: ["Content-Type": "text/event-stream", "X-Count": "2"],
            chunks: [.init(Data("one".utf8)), .init(Data("two".utf8))]
        ), for: "same/stream/order")
        let result = await Self.collect(Self.transport().start(Self.request(path: "stream/order")))
        #expect(result.error == nil)
        guard case .headers(let status, let headers)? = result.events.first else {
            Issue.record("First event must be response headers")
            return
        }
        #expect(status == 200)
        #expect(headers["Content-Type"] == "text/event-stream")
        #expect(headers["X-Count"] == "2")
        var body = Data()
        for event in result.events.dropFirst().dropLast() {
            guard case .bytes(let data) = event else {
                Issue.record("Only body bytes may occur between headers and EOF")
                continue
            }
            body.append(data)
        }
        #expect(body == Data("onetwo".utf8))
        guard case .eof? = result.events.last else { Issue.record("Missing EOF"); return }

    }

    /// Pins URLSession's request inactivity and total-resource backstops to the stream limits.
    @Test func testStreamTimeoutConfigurationUsesIdleAndTotalLimits() {
        let request = Self.request(
            path: "unused",
            firstByte: Double(Limits.defaultFirstByteTimeout),
            idle: Double(Limits.defaultIdleTimeout),
            total: Double(Limits.defaultChatTotalTimeout)
        )
        let configuration = URLSessionConfiguration.ephemeral

        EphemeralStreamTransport.applyStreamTimeouts(to: configuration, request: request)

        #expect(configuration.timeoutIntervalForRequest == 60)
        #expect(configuration.timeoutIntervalForResource == 300)
    }

    /// A short idle deadline must not truncate a longer wait for the first body byte.
    @Test func testInactivityBackstopRespectsLongerFirstByteDeadline() {
        let request = Self.request(path: "unused", firstByte: 60, idle: 5, total: 120)
        let configuration = URLSessionConfiguration.ephemeral
        EphemeralStreamTransport.applyStreamTimeouts(to: configuration, request: request)

        var deadlines = StreamDeadlines(request: request, now: 0)
        #expect(configuration.timeoutIntervalForRequest == 60)
        #expect(deadlines.failure(at: 5) == nil)
        deadlines.receivedBytes(at: 6)
        #expect(deadlines.failure(at: 11)?.isIdleTimeout == true)
    }

    /// Verifies HTTP errors carry no more than the 64 KiB read cap.
    @Test func testNonSuccessBodyIsCappedAt64KiB() async {
        let oversized = Data(repeating: 65, count: Limits.errorBodyReadMaxBytes + 5_000)
        ScriptedURLProtocol.install(.init(status: 503, chunks: [.init(oversized)]), for: "same/stream/http-error")
        let result = await Self.collect(Self.transport().start(Self.request(path: "stream/http-error", maxBytes: 131_072)))
        #expect(result.events.count == 1)
        guard case .headers(let status, _) = result.events.first else {
            Issue.record("HTTP failure must still emit its header event")
            return
        }
        #expect(status == 503)
        guard case .http(let errorStatus, let body)? = result.error else {
            Issue.record("Expected an HTTP terminal error")
            return
        }
        #expect(errorStatus == 503)
        #expect(body.count == Limits.errorBodyReadMaxBytes)
    }

    /// Verifies provider POST redirects are rejected before a second request is followed.
    @Test func testPostRedirectRejected() async {
        ScriptedURLProtocol.install(.init(redirect: "https://same/stream/redirect-target"), for: "same/stream/post")
        ScriptedURLProtocol.install(.init(chunks: [.init(Data("should-not-run".utf8))]), for: "same/stream/redirect-target")
        let result = await Self.collect(Self.transport().start(Self.request(
            path: "stream/post", method: "POST", redirect: .reject
        )))
        #expect(result.error?.isRedirectRejected == true)
        #expect(!ScriptedURLProtocol.wasRequested("same/stream/redirect-target"))
    }

    /// Verifies a same-origin GET redirect succeeds within budget and cross-origin redirects fail.
    @Test func testGetRedirectBudgetAndCrossOriginRejection() async {
        ScriptedURLProtocol.install(.init(redirect: "/stream/get-target"), for: "same/stream/get")
        ScriptedURLProtocol.install(.init(chunks: [.init(Data("accepted".utf8))]), for: "same/stream/get-target")
        let accepted = await Self.collect(Self.transport().start(Self.request(
            path: "stream/get", method: "GET", redirect: .sameOriginMax(1)
        )))
        #expect(accepted.error == nil)
        #expect(accepted.events.count == 3)
        #expect(ScriptedURLProtocol.wasRequested("same/stream/get-target"))

        ScriptedURLProtocol.install(.init(redirect: "https://other/stream/cross-target"), for: "same/stream/cross")
        ScriptedURLProtocol.install(.init(chunks: [.init(Data("blocked".utf8))]), for: "other/stream/cross-target")
        let rejected = await Self.collect(Self.transport().start(Self.request(
            path: "stream/cross", method: "GET", redirect: .sameOriginMax(3)
        )))
        #expect(rejected.error?.isRedirectRejected == true)
        #expect(!ScriptedURLProtocol.wasRequested("other/stream/cross-target"))
    }

    /// Verifies successful response bytes are rejected as soon as they exceed the configured cap.
    @Test func testBodyTooLarge() async {
        ScriptedURLProtocol.install(.init(chunks: [
            .init(Data("abc".utf8)), .init(Data("def".utf8))
        ]), for: "same/stream/too-large")
        let result = await Self.collect(Self.transport().start(Self.request(path: "stream/too-large", maxBytes: 4)))
        guard case .bodyTooLarge(let received)? = result.error else {
            Issue.record("Expected bodyTooLarge terminal error")
            return
        }
        #expect(received == 6)
        // Foundation can coalesce fixture writes into one callback. No callback
        // that exceeds the cap may be forwarded; earlier valid bytes may exist.
        let forwarded = result.events.reduce(0) { count, event in
            if case .bytes(let data) = event { return count + data.count }
            return count
        }
        #expect(forwarded <= 4)
        #expect(!result.events.contains { if case .eof = $0 { true } else { false } })

    }

    /// Verifies headers cannot stop first-byte timing without depending on URLSession buffering.
    @Test func testFirstByteTimeout() {
        let deadlines = StreamDeadlines(request: Self.request(path: "unused", firstByte: 2, idle: 1, total: 10), now: 100)
        #expect(deadlines.failure(at: 101.9) == nil)
        #expect(deadlines.failure(at: 102)?.isFirstByteTimeout == true)
    }

    /// Verifies idle timing starts on bytes, extends with bytes, and never extends total.
    @Test func testIdleTimeout() {
        var deadlines = StreamDeadlines(request: Self.request(path: "unused", firstByte: 8, idle: 2, total: 10), now: 100)
        deadlines.receivedBytes(at: 101)
        #expect(deadlines.next == 103)
        deadlines.receivedBytes(at: 102)
        #expect(deadlines.failure(at: 103) == nil)
        #expect(deadlines.failure(at: 104)?.isIdleTimeout == true)
        deadlines.receivedBytes(at: 109)
        #expect(deadlines.next == 110)
        #expect(deadlines.failure(at: 110)?.isTotalTimeout == true)
    }

    /// Verifies total deadline remains fixed despite periodic body bytes.
    @Test func testTotalTimeout() async {
        ScriptedURLProtocol.install(.init(chunks: [
            .init(Data("a".utf8)), .init(Data("b".utf8), delay: 0.25),
            .init(Data("c".utf8), delay: 0.25), .init(Data("d".utf8), delay: 0.25)
        ]), for: "same/stream/total-timeout")
        let result = await Self.collect(Self.transport().start(Self.request(
            path: "stream/total-timeout", firstByte: 2, idle: 2, total: 0.5
        )))
        #expect(result.error?.isTotalTimeout == true)
    }

    /// Verifies cancel is idempotent and terminates the consumer with `.cancelled`.
    @Test func testCancelIsIdempotent() async throws {
        ScriptedURLProtocol.install(.init(chunks: [.init(Data("later".utf8), delay: 0.5)]), for: "same/stream/cancel")
        let handle = Self.transport().start(Self.request(path: "stream/cancel"))
        var iterator = handle.events.makeAsyncIterator()
        guard case .headers? = try await iterator.next() else {
            Issue.record("Expected response headers before cancellation")
            return
        }
        handle.cancel()
        handle.cancel()
        do {
            _ = try await iterator.next()
            Issue.record("Expected cancellation to throw")
        } catch let error as TransportError {
            #expect(error.isCancelled)
        }
    }

    /// Cancellation before asset admission must resume its continuation instead of hanging.
    @Test func testAssetCancellationBeforeStart() async {
        let fetcher = Self.assetTransfer()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await fetcher.fetch(.init(url: URL(string: "https://cancel.invalid/asset")!, maxBytes: 10, timeout: 10, maxRedirects: 0))
        }
        do { _ = try await task.value; Issue.record("Expected asset cancellation") }
        catch let error as TransportError { #expect(error.isCancelled) }
        catch { Issue.record("Expected typed transport cancellation") }
    }

    /// Verifies external assets use a bare GET and return content type and final URL.
    @Test func testAssetGetHasNoCredentialsOrReferer() async throws {
        ScriptedURLProtocol.install(.init(
            headers: ["Content-Type": "image/png"], chunks: [.init(Data([1, 2, 3]))], expectBareAsset: true
        ), for: "asset-host/assets/get")
        let url = URL(string: "https://asset-host/assets/get")!
        let result = try await Self.assetTransfer().fetch(AssetRequest(url: url, maxBytes: 10, timeout: 1, maxRedirects: 1))
        #expect(result.bytes == Data([1, 2, 3]))
        #expect(result.contentType == "image/png")
        #expect(result.finalURL == url)
        #expect(ScriptedURLProtocol.assetRequestWasBare)
    }

    /// Verifies an external asset byte cap is enforced incrementally.
    @Test func testAssetByteCap() async {
        ScriptedURLProtocol.install(.init(chunks: [.init(Data([1, 2, 3, 4]))]), for: "asset-host/assets/too-large")
        let url = URL(string: "https://asset-host/assets/too-large")!
        do {
            _ = try await Self.assetTransfer().fetch(AssetRequest(url: url, maxBytes: 3, timeout: 1, maxRedirects: 0))
            Issue.record("Expected asset byte cap failure")
        } catch let error as TransportError {
            #expect(error.isBodyTooLarge(received: 4))
        } catch {
            Issue.record("Unexpected non-transport failure")
        }
    }

    /// Creates a stream transport with only the scripted mock protocol installed.
    private static func transport() -> EphemeralStreamTransport {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ScriptedURLProtocol.self]
        return EphemeralStreamTransport(configuration: configuration)
    }

    /// Creates a separate asset transport with the same mock-only protocol hook.
    private static func assetTransfer() -> EphemeralAssetTransfer {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ScriptedURLProtocol.self]
        return EphemeralAssetTransfer(configuration: configuration)
    }

    /// Builds a synthetic stream request with bounded, overridable policy settings.
    private static func request(
        path: String,
        method: String = "POST",
        redirect: RedirectPolicy = .reject,
        maxBytes: Int = 1_024,
        firstByte: Double = 1,
        idle: Double = 1,
        total: Double = 2
    ) -> StreamRequest {
        StreamRequest(
            url: URL(string: "https://same/\(path)")!, method: method, headers: ["X-Synthetic": "value"],
            body: method == "POST" ? Data("{}".utf8) : nil,
            firstByteTimeout: firstByte, idleTimeout: idle, totalTimeout: total,
            maxBodyBytes: maxBytes, redirectPolicy: redirect
        )
    }

    /// Collects events and records only the typed transport terminal error.
    private static func collect(_ handle: StreamHandle) async -> CollectedEvents {
        var events: [StreamEvent] = []
        do {
            for try await event in handle.events { events.append(event) }
            return CollectedEvents(events: events, error: nil)
        } catch let error as TransportError {
            return CollectedEvents(events: events, error: error)
        } catch {
            return CollectedEvents(events: events, error: .connection("unexpected-error"))
        }
    }
}

/// Stores one scripted HTTP response, including delayed byte chunks or a redirect.
private struct ScriptedResponse {
    /// One delayed body chunk in a mock response script.
    struct Chunk {
        let bytes: Data
        let delay: TimeInterval
        /// Converts a byte payload and delay into one ordered fixture step.
        init(_ bytes: Data, delay: TimeInterval = 0) { self.bytes = bytes; self.delay = delay }
    }
    let status: Int
    let headers: [String: String]
    let chunks: [Chunk]
    let redirect: String?
    let expectBareAsset: Bool

    /// Initializes one immutable script for a mocked HTTP response.
    init(
        status: Int = 200,
        headers: [String: String] = [:],
        chunks: [Chunk] = [],
        redirect: String? = nil,
        expectBareAsset: Bool = false
    ) {
        self.status = status
        self.headers = headers
        self.chunks = chunks
        self.redirect = redirect
        self.expectBareAsset = expectBareAsset
    }
}

/// Captures deterministic scripts and request privacy observations across URLProtocol instances.
private enum ScriptedURLProtocolRegistry {
    private static let lock = NSLock()
    private static var scripts: [String: ScriptedResponse] = [:]
    private static var requests: Set<String> = []
    private static var bareAsset = false

    /// Registers one one-shot response for a synthetic host/path key.
    static func install(_ response: ScriptedResponse, key: String) {
        lock.lock(); defer { lock.unlock() }
        scripts[key] = response
    }

    /// Claims a response script and records safe request facts before loading.
    static func claim(_ request: URLRequest) -> ScriptedResponse? {
        lock.lock(); defer { lock.unlock() }
        guard let url = request.url else { return nil }
        let key = "\(url.host ?? "")\(url.path)"
        requests.insert(key)
        let script = scripts.removeValue(forKey: key)
        if script?.expectBareAsset == true {
            bareAsset = request.value(forHTTPHeaderField: "Authorization") == nil &&
                request.value(forHTTPHeaderField: "Referer") == nil &&
                request.value(forHTTPHeaderField: "Cookie") == nil &&
                request.httpMethod == "GET"
        }
        return script
    }

    /// Reports whether a redirect destination request was observed.
    static func wasRequested(_ key: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return requests.contains(key)
    }

    /// Reports the last asset request's privacy check result.
    static var assetRequestWasBare: Bool {
        lock.lock(); defer { lock.unlock() }
        return bareAsset
    }
}

/// Serves local mock responses and never opens a socket or writes response data to disk.
private final class ScriptedURLProtocol: URLProtocol, @unchecked Sendable {
    private let stateLock = NSLock()
    private var stopped = false
    private var script: ScriptedResponse?

    /// Claims only the synthetic HTTPS fixtures (unregistered URLs fail locally).
    override class func canInit(with request: URLRequest) -> Bool { request.url?.scheme == "https" }

    /// Returns the original request unchanged because mock requests have no cache identity.
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    /// Starts the registered local response or fails cleanly for an unregistered fixture.
    override func startLoading() {
        guard let script = ScriptedURLProtocolRegistry.claim(request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.resourceUnavailable))
            return
        }
        self.script = script
        if let location = script.redirect {
            let target = URL(string: location, relativeTo: request.url)!.absoluteURL
            let headers = ["Location": target.absoluteString]
            let response = HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: headers)!
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
            return
        }
        let response = HTTPURLResponse(
            url: request.url!, statusCode: script.status, httpVersion: "HTTP/1.1", headerFields: script.headers
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        deliverChunk(at: 0)
    }

    /// Cancels delayed fixture delivery when URLSession terminates a request.
    override func stopLoading() {
        stateLock.lock(); stopped = true; stateLock.unlock()
    }

    /// Delivers one chunk after its scripted delay, then finishes the response.
    private func deliverChunk(at index: Int) {
        guard !isStopped else { return }
        guard let script else { return }
        guard script.chunks.indices.contains(index) else {
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        let chunk = script.chunks[index]
        let delivery = { [weak self] in
            guard let self, !self.isStopped else { return }
            self.client?.urlProtocol(self, didLoad: chunk.bytes)
            self.deliverChunk(at: index + 1)
        }
        if chunk.delay > 0 {
            DispatchQueue.global().asyncAfter(deadline: .now() + chunk.delay, execute: delivery)
        } else {
            delivery()
        }
    }

    /// Reads the synchronized cancellation flag used by scheduled mock chunks.
    private var isStopped: Bool {
        stateLock.lock(); defer { stateLock.unlock() }
        return stopped
    }
}

/// Stores collected events and the transport's safe terminal error, if any.
private struct CollectedEvents {
    let events: [StreamEvent]
    let error: TransportError?
}

/// Provides test-only predicates for stable TransportError pattern matching.
private extension TransportError {
    /// Checks the caller-cancel terminal case.
    var isCancelled: Bool { if case .cancelled = self { return true }; return false }
    /// Checks the first-body-byte deadline case.
    var isFirstByteTimeout: Bool { if case .firstByteTimeout = self { return true }; return false }
    /// Checks the inter-byte inactivity deadline case.
    var isIdleTimeout: Bool { if case .idleTimeout = self { return true }; return false }
    /// Checks the absolute operation deadline case.
    var isTotalTimeout: Bool { if case .totalTimeout = self { return true }; return false }
    /// Checks the redirect policy rejection case.
    var isRedirectRejected: Bool { if case .redirectRejected = self { return true }; return false }
    /// Checks the exact received byte count in a body-too-large failure.
    func isBodyTooLarge(received: Int) -> Bool {
        if case .bodyTooLarge(let actual) = self { return actual == received }
        return false
    }
}

/// Exposes registry controls for scripted transport tests.
private extension ScriptedURLProtocol {
    /// Registers a local response keyed by mock host and path.
    static func install(_ response: ScriptedResponse, for key: String) {
        ScriptedURLProtocolRegistry.install(response, key: key)
    }
    /// Checks whether a redirect destination received a request.
    static func wasRequested(_ key: String) -> Bool { ScriptedURLProtocolRegistry.wasRequested(key) }
    /// Returns the most recently recorded bare asset-request check.
    static var assetRequestWasBare: Bool { ScriptedURLProtocolRegistry.assetRequestWasBare }
}
