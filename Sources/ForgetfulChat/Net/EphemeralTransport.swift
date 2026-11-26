// EphemeralTransport.swift — bounded RAM-only URLSession transport for
// provider streams and unauthenticated external assets.
import Foundation

/// Creates one isolated ephemeral URLSession for every provider stream.
/// The injectable configuration initializer is an internal deterministic test seam.
public final class EphemeralStreamTransport: StreamTransport, @unchecked Sendable {
    private let configurationTemplate: URLSessionConfiguration?

    /// Initializes the production transport, optionally with URLProtocol test hooks.
    public init(configuration: URLSessionConfiguration? = nil) {
        configurationTemplate = configuration.map { $0.copy() as! URLSessionConfiguration }
    }

    /// Starts a data task and returns its ordered event stream immediately.
    public func start(_ request: StreamRequest) -> StreamHandle {
        let state = StreamSessionState(request: request)
        // AsyncThrowingStream invokes this closure immediately. Install its
        // continuation before resuming URLSession; events buffer until consumed.
        let events = AsyncThrowingStream<StreamEvent, any Error> { continuation in
            state.install(continuation: continuation)
            continuation.onTermination = { @Sendable termination in
                if case .cancelled = termination { state.cancel() }
            }
            state.begin(configuration: EphemeralSessionConfiguration.make(from: configurationTemplate))
        }
        return EphemeralHandle(events: events, state: state)
    }

    /// Applies Foundation's backstops without cutting the first-byte deadline short.
    /// Its inactivity timer applies before and after the first byte, so the
    /// monotonic watchdog enforces a shorter, phase-specific deadline.
    static func applyStreamTimeouts(to configuration: URLSessionConfiguration, request: StreamRequest) {
        configuration.timeoutIntervalForRequest = max(request.firstByteTimeout, request.idleTimeout)
        configuration.timeoutIntervalForResource = request.totalTimeout
    }
}

/// Fetches a remote asset with a separate, unauthenticated ephemeral session.
/// The optional configuration exists only to install deterministic URLProtocol fixtures.
public final class EphemeralAssetTransfer: AssetTransfer, @unchecked Sendable {
    private let configurationTemplate: URLSessionConfiguration?

    /// Initializes the asset fetcher, optionally with URLProtocol test hooks.
    public init(configuration: URLSessionConfiguration? = nil) {
        configurationTemplate = configuration.map { $0.copy() as! URLSessionConfiguration }
    }

    /// Performs a bounded plain GET and returns bytes plus response metadata.
    public func fetch(_ request: AssetRequest) async throws -> AssetResult {
        let state = AssetSessionState(request: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                state.begin(
                continuation: continuation,
                configuration: EphemeralSessionConfiguration.make(
                    from: configurationTemplate,
                    assetHeaders: true
                )
                )
            }
        } onCancel: {
            state.cancel()
        }
    }
}

/// Applies the privacy-critical settings to each new session configuration.
private enum EphemeralSessionConfiguration {
    /// Copies test hooks but forcibly disables all URLSession persistence facilities.
    static func make(
        from template: URLSessionConfiguration?,
        assetHeaders: Bool = false
    ) -> URLSessionConfiguration {
        let configuration = template.map { $0.copy() as! URLSessionConfiguration } ?? .ephemeral
        configuration.urlCache = URLCache(memoryCapacity: 0, diskCapacity: 0, diskPath: nil)
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.waitsForConnectivity = false
        configuration.isDiscretionary = false
        configuration.httpAdditionalHeaders = assetHeaders ? [:] : nil
        return configuration
    }
}

/// Owns one streaming session, its bounded buffers, deadlines and terminal transition.
fileprivate final class StreamSessionState: NSObject, URLSessionDataDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    fileprivate typealias Continuation = AsyncThrowingStream<StreamEvent, any Error>.Continuation

    /// Resources detached by the single terminal-state transition.
    private struct Cleanup {
        let continuation: Continuation?
        let task: URLSessionDataTask?
        let session: URLSession?
        let watcher: Task<Void, Never>?
        let terminal: Terminal
    }

    /// The one terminal result delivered to the event consumer.
    private enum Terminal {
        case eof
        case failure(TransportError)
    }

    private let lock = NSRecursiveLock()
    private var request: StreamRequest?
    private let maxBodyBytes: Int
    private let idleTimeout: Double
    private let redirectPolicy: RedirectPolicy
    private var continuation: Continuation?
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var watcher: Task<Void, Never>?
    private var terminal = false
    private var statusCode: Int?
    private var isSuccessfulResponse = false
    private var responseHeadersSent = false
    private var sawBodyByte = false
    private var receivedBodyBytes = 0
    private var errorBody = Data()
    private var redirectCount = 0
    private var currentURL: URL?
    private var deadlines: StreamDeadlines?

    /// Stores request ownership and initializes redirect comparison at its origin.
    init(request: StreamRequest) {
        self.request = request
        maxBodyBytes = request.maxBodyBytes
        idleTimeout = request.idleTimeout
        redirectPolicy = request.redirectPolicy
        currentURL = request.url
        super.init()
    }

    /// Installs the stream continuation before any callback can arrive.
    fileprivate func install(continuation: Continuation) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()
    }

    /// Creates, attaches and resumes this request's fresh ephemeral session.
    func begin(configuration: URLSessionConfiguration) {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        guard !terminal, let request else { lock.unlock(); return }
        deadlines = StreamDeadlines(request: request, now: now)
        EphemeralStreamTransport.applyStreamTimeouts(to: configuration, request: request)
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        urlRequest.timeoutInterval = configuration.timeoutIntervalForRequest
        urlRequest.httpShouldHandleCookies = false
        for (name, value) in request.headers { urlRequest.setValue(value, forHTTPHeaderField: name) }
        let task = session.dataTask(with: urlRequest)
        self.session = session
        self.task = task
        watcher = Task { [weak self] in await self?.watchDeadlines() }
        lock.unlock()
        task.resume()
    }

    /// Converts caller cancellation into one idempotent terminal signal.
    func cancel() {
        terminate(.failure(.cancelled))
    }

    /// Emits exactly one final response header event before any body event.
    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse else {
            completionHandler(.cancel)
            terminate(.failure(.connection("invalid-response")))
            return
        }

        lock.lock()
        guard !terminal else { lock.unlock(); completionHandler(.cancel); return }
        #if FORGETFULCHAT_SMOKE_TRACE
        recordSmokeTrace("transport.headers", count: http.statusCode)
        #endif
        statusCode = http.statusCode
        isSuccessfulResponse = (200...299).contains(http.statusCode)
        let fields = Self.headerMap(http.allHeaderFields)
        responseHeadersSent = true
        let yielded = continuation?.yield(.headers(status: http.statusCode, headers: fields))
        let wasTerminated: Bool
        if let yielded, case .terminated = yielded { wasTerminated = true } else { wasTerminated = false }
        let cleanup = wasTerminated ? takeCleanupLocked(.failure(.cancelled)) : nil
        lock.unlock()
        completionHandler(cleanup == nil ? .allow : .cancel)
        if let cleanup { perform(cleanup) }
    }

    /// Enforces successful and error-body caps before retaining or forwarding bytes.
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !data.isEmpty else { return }
        var cleanup: Cleanup?
        lock.lock()
        guard !terminal, responseHeadersSent, let statusCode else { lock.unlock(); return }
        #if FORGETFULCHAT_SMOKE_TRACE
        recordSmokeTrace("transport.bytes", count: data.count)
        #endif
        if !sawBodyByte {
            // The idle deadline can precede the sleeping first-byte watchdog.
            // Re-arm once when the deadline regime changes; later bytes only
            // extend the deadline, which the existing watchdog rechecks.
            watcher?.cancel()
            watcher = Task { [weak self] in await self?.watchDeadlines() }
        }
        sawBodyByte = true
        deadlines?.receivedBytes(at: ProcessInfo.processInfo.systemUptime)
        let (newCount, overflow) = receivedBodyBytes.addingReportingOverflow(data.count)
        receivedBodyBytes = overflow ? Int.max : newCount

        if isSuccessfulResponse {
            guard !overflow, receivedBodyBytes <= max(0, maxBodyBytes) else {
                cleanup = takeCleanupLocked(.failure(.bodyTooLarge(receivedBodyBytes)))
                lock.unlock()
                if let cleanup { perform(cleanup) }
                return
            }
            let yielded = continuation?.yield(.bytes(data))
            if let yielded, case .terminated = yielded {
                cleanup = takeCleanupLocked(.failure(.cancelled))
            }
        } else {
            let cap = min(max(0, maxBodyBytes), Limits.errorBodyReadMaxBytes)
            let remaining = max(0, cap - errorBody.count)
            if remaining > 0 { errorBody.append(data.prefix(remaining)) }
            if data.count > remaining {
                cleanup = takeCleanupLocked(.failure(.http(status: statusCode, body: errorBody)))
            }
        }
        lock.unlock()
        if let cleanup { perform(cleanup) }
    }

    /// Ends successful responses at EOF or returns a bounded HTTP error body.
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        guard !terminal else { lock.unlock(); return }
        #if FORGETFULCHAT_SMOKE_TRACE
        recordSmokeTrace(error == nil ? "transport.complete" : "transport.error")
        #endif
        let status = statusCode
        let body = errorBody
        lock.unlock()
        if error != nil {
            terminate(.failure(.connection("network-error")))
        } else if let status, (200...299).contains(status) {
            terminate(.eof)
        } else if let status {
            terminate(.failure(.http(status: status, body: body)))
        } else {
            terminate(.failure(.connection("invalid-response")))
        }
    }

    /// Rejects unsafe redirects and enforces the configured same-origin budget.
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        lock.lock()
        guard !terminal else { lock.unlock(); completionHandler(nil); return }
        let destination = newRequest.url
        let mayRedirect: Bool
        switch redirectPolicy {
        case .reject:
            mayRedirect = false
        case .sameOriginMax(let maximum):
            mayRedirect = maximum >= 0 && redirectCount < maximum &&
                destination.flatMap { target in currentURL.map { Self.sameOrigin($0, target) } } == true
        }
        if mayRedirect, let destination {
            redirectCount += 1
            currentURL = destination
        }
        lock.unlock()
        if mayRedirect {
            completionHandler(newRequest)
        } else {
            completionHandler(nil)
            terminate(.failure(.redirectRejected))
        }
    }

    /// Waits against monotonic absolute deadlines, rechecking after every body byte.
    private func watchDeadlines() async {
        while !Task.isCancelled, let delay = nextDeadlineWait() {
            let nanoseconds = UInt64(min(delay * 1_000_000_000, Double(UInt64.max)))
            do { try await Task.sleep(nanoseconds: nanoseconds) }
            catch { return }
        }
    }

    /// Computes the next wait or atomically claims the first expired deadline.
    private func nextDeadlineWait() -> TimeInterval? {
        lock.lock()
        guard !terminal else { lock.unlock(); return nil }
        let now = ProcessInfo.processInfo.systemUptime
        guard let deadlines else { lock.unlock(); return nil }
        let nextDeadline = deadlines.next
        if let failure = deadlines.failure(at: now) {
            let cleanup = takeCleanupLocked(.failure(failure))
            lock.unlock()
            if let cleanup { perform(cleanup) }
            return nil
        }
        let delay = max(0.001, nextDeadline - now)
        lock.unlock()
        return delay
    }

    /// Marks this state terminal and detaches every retained object exactly once.
    private func terminate(_ terminal: Terminal) {
        lock.lock()
        let cleanup = takeCleanupLocked(terminal)
        lock.unlock()
        if let cleanup { perform(cleanup) }
    }

    /// Performs the locked terminal transition and returns resources to release outside the lock.
    private func takeCleanupLocked(_ terminal: Terminal) -> Cleanup? {
        guard !self.terminal else { return nil }
        self.terminal = true
        let cleanup = Cleanup(continuation: continuation, task: task, session: session, watcher: watcher, terminal: terminal)
        continuation = nil
        task = nil
        session = nil
        watcher = nil
        request = nil
        statusCode = nil
        isSuccessfulResponse = false
        responseHeadersSent = false
        sawBodyByte = false
        receivedBodyBytes = 0
        errorBody.removeAll(keepingCapacity: false)
        redirectCount = 0
        currentURL = nil
        deadlines = nil
        return cleanup
    }

    /// Cancels/invalidate session resources and closes the event stream terminally.
    private func perform(_ cleanup: Cleanup) {
        cleanup.watcher?.cancel()
        cleanup.task?.cancel()
        cleanup.session?.invalidateAndCancel()
        switch cleanup.terminal {
        case .eof:
            cleanup.continuation?.yield(.eof)
            cleanup.continuation?.finish()
        case .failure(let error):
            cleanup.continuation?.finish(throwing: error)
        }
    }

    /// Returns a safe first-value string map for HTTP response headers.
    private static func headerMap(_ fields: [AnyHashable: Any]) -> [String: String] {
        var result: [String: String] = [:]
        for (key, rawValue) in fields {
            guard let name = scalarString(key.base) else { continue }
            let first: Any
            if let array = rawValue as? [Any], let value = array.first { first = value }
            else if let array = rawValue as? NSArray, let value = array.firstObject { first = value }
            else { first = rawValue }
            if let value = scalarString(first) { result[name] = value }
        }
        return result
    }

    /// Converts only Foundation scalar header keys and values to safe strings.
    private static func scalarString(_ value: Any) -> String? {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    /// Compares normalized scheme, host and effective port while rejecting userinfo.
    private static func sameOrigin(_ lhs: URL, _ rhs: URL) -> Bool {
        guard let left = URLComponents(url: lhs, resolvingAgainstBaseURL: false),
              let right = URLComponents(url: rhs, resolvingAgainstBaseURL: false),
              left.user == nil, left.password == nil, right.user == nil, right.password == nil,
              let leftScheme = left.scheme?.lowercased(), let rightScheme = right.scheme?.lowercased(),
              let leftHost = left.host?.lowercased(), let rightHost = right.host?.lowercased(),
              leftScheme == rightScheme, leftHost == rightHost else { return false }
        let leftPort = left.port ?? (leftScheme == "https" ? 443 : (leftScheme == "http" ? 80 : nil))
        let rightPort = right.port ?? (rightScheme == "https" ? 443 : (rightScheme == "http" ? 80 : nil))
        return leftPort != nil && leftPort == rightPort
    }
}

/// Exposes events and cancellation without exposing mutable session state.
private final class EphemeralHandle: StreamHandle, @unchecked Sendable {
    let events: AsyncThrowingStream<StreamEvent, any Error>
    private let state: StreamSessionState

    /// Retains one request's state while its event sequence is in use.
    init(events: AsyncThrowingStream<StreamEvent, any Error>, state: StreamSessionState) {
        self.events = events
        self.state = state
    }

    /// Cancels the underlying task once and terminates the stream with `.cancelled`.
    func cancel() { state.cancel() }
}

/// Owns one bounded external asset GET and its total deadline.
fileprivate final class AssetSessionState: NSObject, URLSessionDataDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    fileprivate typealias Continuation = CheckedContinuation<AssetResult, Error>

    /// Resources detached when the asset result or failure is committed.
    private struct Cleanup {
        let continuation: Continuation?
        let task: URLSessionDataTask?
        let session: URLSession?
        let timer: Task<Void, Never>?
        let result: Result<AssetResult, Error>
    }

    private let lock = NSRecursiveLock()
    private var request: AssetRequest?
    private let maxBytes: Int
    private let timeout: Double
    private let maxRedirects: Int
    private var initialURL: URL?
    private var continuation: Continuation?
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var timer: Task<Void, Never>?
    private var terminal = false
    private var response: HTTPURLResponse?
    private var responseURL: URL?
    private var bytes = Data()
    private var receivedByteCount = 0
    private var redirectCount = 0
    private var currentURL: URL?
    private var deadline: TimeInterval = 0

    /// Stores the fetch request and original redirect origin.
    init(request: AssetRequest) {
        self.request = request
        maxBytes = request.maxBytes
        timeout = request.timeout
        maxRedirects = min(request.maxRedirects, Limits.maxSameOriginAssetRedirects)
        initialURL = request.url
        currentURL = request.url
        super.init()
    }

    /// Creates and starts a plain GET with a total monotonic deadline.
    fileprivate func begin(continuation: Continuation, configuration: URLSessionConfiguration) {
        lock.lock()
        guard !terminal, let request else {
            lock.unlock()
            continuation.resume(throwing: TransportError.cancelled)
            return
        }
        self.continuation = continuation
        guard maxBytes >= 0, timeout > 0, maxRedirects >= 0 else {
            lock.unlock()
            if maxBytes < 0 { finish(.failure(TransportError.bodyTooLarge(0))) }
            else if timeout <= 0 { finish(.failure(TransportError.totalTimeout)) }
            else { finish(.failure(TransportError.redirectRejected)) }
            return
        }
        deadline = ProcessInfo.processInfo.systemUptime + timeout
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = "GET"
        urlRequest.httpShouldHandleCookies = false
        urlRequest.timeoutInterval = max(1, timeout)
        let task = session.dataTask(with: urlRequest)
        self.session = session
        self.task = task
        timer = Task { [weak self] in await self?.watchDeadline() }
        lock.unlock()
        task.resume()
    }

    /// Cancels an asset fetch even if the Swift task is cancelled before begin().
    func cancel() { finish(.failure(TransportError.cancelled)) }

    /// Stores response metadata needed for the returned AssetResult.
    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse else {
            completionHandler(.cancel)
            finish(.failure(TransportError.connection("invalid-response")))
            return
        }
        lock.lock()
        guard !terminal else { lock.unlock(); completionHandler(.cancel); return }
        self.response = http
        responseURL = http.url
        lock.unlock()
        completionHandler(.allow)
    }

    /// Retains only bytes within the success or bounded HTTP-error budget.
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !data.isEmpty else { return }
        lock.lock()
        guard !terminal else { lock.unlock(); return }
        let (count, overflow) = receivedByteCount.addingReportingOverflow(data.count)
        receivedByteCount = overflow ? Int.max : count
        guard let response else { lock.unlock(); return }
        let cap = (200...299).contains(response.statusCode)
            ? max(0, maxBytes)
            : min(max(0, maxBytes), Limits.errorBodyReadMaxBytes)
        let remaining = max(0, cap - bytes.count)
        if remaining > 0 { bytes.append(data.prefix(remaining)) }
        let exceeded = overflow || count > cap
        lock.unlock()
        if exceeded {
            if (200...299).contains(response.statusCode) {
                finish(.failure(TransportError.bodyTooLarge(count)))
            } else {
                finish(.failure(TransportError.http(status: response.statusCode, body: snapshotBytes())))
            }
        }
    }

    /// Completes the asset result at EOF or returns its bounded HTTP failure.
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        guard !terminal else { lock.unlock(); return }
        let response = self.response
        let body = bytes
        let finalURL = responseURL ?? initialURL
        lock.unlock()
        guard let finalURL else {
            finish(.failure(TransportError.connection("invalid-response")))
            return
        }
        if error != nil {
            finish(.failure(TransportError.connection("network-error")))
        } else if let response, (200...299).contains(response.statusCode) {
            let result = AssetResult(bytes: body, contentType: response.value(forHTTPHeaderField: "Content-Type"), finalURL: finalURL)
            finish(.success(result))
        } else if let response {
            finish(.failure(TransportError.http(status: response.statusCode, body: body)))
        } else {
            finish(.failure(TransportError.connection("invalid-response")))
        }
    }

    /// Allows only same-origin redirects within the caller's bounded budget.
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        lock.lock()
        guard !terminal else { lock.unlock(); completionHandler(nil); return }
        let target = newRequest.url
        let allowed = redirectCount < maxRedirects &&
            target.flatMap { destination in currentURL.map { Self.sameOrigin($0, destination) } } == true
        if allowed, let target {
            redirectCount += 1
            currentURL = target
        }
        lock.unlock()
        if allowed {
            completionHandler(newRequest)
        } else {
            completionHandler(nil)
            finish(.failure(TransportError.redirectRejected))
        }
    }

    /// Enforces the whole-fetch deadline using system uptime, not wall-clock time.
    private func watchDeadline() async {
        while !Task.isCancelled, let remaining = remainingUntilDeadline() {
            if remaining <= 0 {
                finish(.failure(TransportError.totalTimeout))
                return
            }
            do { try await Task.sleep(nanoseconds: UInt64(max(0.001, remaining) * 1_000_000_000)) }
            catch { return }
        }
    }

    /// Returns time remaining unless another terminal path already owns completion.
    private func remainingUntilDeadline() -> TimeInterval? {
        lock.lock(); defer { lock.unlock() }
        guard !terminal else { return nil }
        return deadline - ProcessInfo.processInfo.systemUptime
    }

    /// Returns a bounded snapshot of the current HTTP error body.
    private func snapshotBytes() -> Data {
        lock.lock(); defer { lock.unlock() }
        return bytes
    }

    /// Completes exactly once and releases session, task, timer and retained bytes.
    private func finish(_ result: Result<AssetResult, Error>) {
        lock.lock()
        guard !terminal else { lock.unlock(); return }
        terminal = true
        let cleanup = Cleanup(continuation: continuation, task: task, session: session, timer: timer, result: result)
        continuation = nil
        task = nil
        session = nil
        timer = nil
        request = nil
        response = nil
        responseURL = nil
        initialURL = nil
        currentURL = nil
        redirectCount = 0
        deadline = 0
        bytes.removeAll(keepingCapacity: false)
        receivedByteCount = 0
        lock.unlock()

        cleanup.timer?.cancel()
        cleanup.task?.cancel()
        cleanup.session?.invalidateAndCancel()
        switch cleanup.result {
        case .success(let result): cleanup.continuation?.resume(returning: result)
        case .failure(let error): cleanup.continuation?.resume(throwing: error)
        }
    }

    /// Compares normalized origins and refuses userinfo-bearing targets.
    private static func sameOrigin(_ lhs: URL, _ rhs: URL) -> Bool {
        guard let left = URLComponents(url: lhs, resolvingAgainstBaseURL: false),
              let right = URLComponents(url: rhs, resolvingAgainstBaseURL: false),
              left.user == nil, left.password == nil, right.user == nil, right.password == nil,
              let leftScheme = left.scheme?.lowercased(), let rightScheme = right.scheme?.lowercased(),
              let leftHost = left.host?.lowercased(), let rightHost = right.host?.lowercased(),
              leftScheme == rightScheme, leftHost == rightHost else { return false }
        let leftPort = left.port ?? (leftScheme == "https" ? 443 : (leftScheme == "http" ? 80 : nil))
        let rightPort = right.port ?? (rightScheme == "https" ? 443 : (rightScheme == "http" ? 80 : nil))
        return leftPort != nil && leftPort == rightPort
    }
}

/// Pure monotonic deadline policy, independent of Foundation's callback buffering.
struct StreamDeadlines {
    private let first: TimeInterval
    private let total: TimeInterval
    private let idleInterval: TimeInterval
    private var idle: TimeInterval?

    /// Starts first-byte and total clocks at request admission.
    init(request: StreamRequest, now: TimeInterval) {
        first = now + max(0, request.firstByteTimeout)
        total = now + max(0, request.totalTimeout)
        idleInterval = max(0, request.idleTimeout)
    }

    /// Only actual body bytes move the idle clock; headers never satisfy first-byte.
    mutating func receivedBytes(at now: TimeInterval) { idle = now + idleInterval }

    /// Earliest live deadline; total never resets with heartbeats.
    var next: TimeInterval { min(idle ?? first, total) }

    /// Resolves the elapsed deadline with total taking precedence on equal boundaries.
    func failure(at now: TimeInterval) -> TransportError? {
        guard now >= next else { return nil }
        if total <= (idle ?? first) { return .totalTimeout }
        return idle == nil ? .firstByteTimeout : .idleTimeout
    }
}
