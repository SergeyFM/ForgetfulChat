// AdversarialTransportSocketTests.swift — bounded URLSession framing and cadence reproducers.
import Darwin
import Foundation
import Testing
@testable import ForgetfulChat

/// Exercises production transport and coordinator behavior against synthetic real TCP peers.
struct AdversarialTransportSocketTests {
    /// Requires incremental HTTP chunk decoding when Content-Length is absent.
    @Test func testChunkedSSEBodyWithoutContentLength() async throws {
        let body = Data(("data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"chunked\"},\"finish_reason\":\"stop\"}]}\n\n" +
                         "data: [DONE]\n\n").utf8)
        let server = try AdversarialSocketServer(plan: .chunked(body))
        let (result, completedInTime, elapsed) = await collect(from: server)

        #expect(completedInTime, "Chunked response collection must obey the hard deadline.")
        #expect(elapsed < 4.5, "Chunked response must not outlive the hard deadline.")
        #expect(result.error == nil)
        #expect(result.events.filter { if case .eof = $0 { true } else { false } }.count == 1)
        #expect(receivedBody(in: result.events) == body)
    }

    /// Confirms a response whose first network byte is delayed stays within transport deadlines.
    @Test func testDelayedFirstResponseByteIsBounded() async throws {
        let body = Data("data: [DONE]\n\n".utf8)
        let server = try AdversarialSocketServer(plan: .delayedHeaders(body, delay: 0.35))
        let (result, completedInTime, elapsed) = await collect(from: server)

        #expect(completedInTime, "The delayed first byte must not outlive the hard deadline.")
        #expect(elapsed >= 0.30, "The fixture must actually delay its first response byte.")
        #expect(result.error == nil)
        #expect(receivedBody(in: result.events) == body)
    }

    /// Requires RequestCoordinator to finish on [DONE] while the HTTP/1.1 peer keeps the socket open.
    @Test @MainActor func testCoordinatorCompletesOnDoneBeforeKeepAliveClose() async throws {
        let body = Data(("data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"PONG\"},\"finish_reason\":\"stop\"}]}\n\n" +
                         "data: [DONE]\n\n").utf8)
        let timeline = SocketEventTimeline()
        let server = try AdversarialSocketServer(plan: .keepAlive(body), timeline: timeline)
        defer { server.releaseKeepAlive() }
        let snapshot = RequestSnapshot(
            id: UUID(), chatID: UUID(), opToken: UUID(), providerID: UUID(),
            modelID: "synthetic-model",
            baseURL: URL(string: "http://127.0.0.1:\(server.port)/v1")!,
            operationPath: "chat/completions",
            headers: ["Content-Type": "application/json", "Accept": "text/event-stream"],
            body: ["model": .string("synthetic-model"), "stream": .bool(true), "n": .number(1),
                   "messages": .array([.object(["role": .string("user"), "content": .string("Reply with exactly: PONG")])])],
            thoughtProfile: .default,
            timeouts: .init(firstByte: 2, idle: 1, total: 3),
            createdAt: Date(timeIntervalSince1970: 1)
        )
        let operation = OperationHandle(
            opToken: snapshot.opToken, generation: 0, chatID: snapshot.chatID,
            kind: .chat, snapshotID: snapshot.id, targetMessageID: UUID(), snapshot: snapshot
        )
        let observer = AdversarialOperationObserver(timeline: timeline)
        let coordinator = RequestCoordinator(transport: TimelineStreamTransport(timeline: timeline), assetTransfer: nil)
        let startedAt = ProcessInfo.processInfo.systemUptime
        timeline.record("test.request-write-start")
        coordinator.start(handle: operation, observer: observer)
        // Keep the assertion bounded while allowing parallel suites to schedule the local response and main-actor observer.
        let deadline = startedAt + 5
        timeline.record("test.deadline-scheduled +5.000s")
        while observer.outcomes.isEmpty && ProcessInfo.processInfo.systemUptime < deadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        let deliveredBeforeDeadline = !observer.outcomes.isEmpty
        timeline.record(deliveredBeforeDeadline ? "test.outcome-before-deadline" : "test.deadline-expired")
        if !deliveredBeforeDeadline {
            print("HTTP/1.1 keep-alive diagnostic timeline:\n\(timeline.snapshot())")
            coordinator.cancel(chatID: snapshot.chatID)
        }

        #expect(deliveredBeforeDeadline, "The coordinator must not wait for TCP close after a valid [DONE].")
        #expect(observer.answerText == "PONG")
        #expect(server.responseCloseUptime == nil, "The peer must still be holding the keep-alive socket open at completion.")
        guard case .completed(let reason)? = observer.outcomes.first else {
            Issue.record("Expected a completed coordinator outcome while the peer remained open.")
            return
        }
        #expect(reason == "stop")
    }

    /// Ensures separated SSE frames arrive under the idle and total deadlines without losing bytes.
    @Test func testSlowSSEFrameCadenceRemainsWithinDeadlines() async throws {
        let frames = [
            Data("data: {\"choices\":[{\"index\":0,\"delta\":{\"role\":\"assistant\"},\"finish_reason\":null}]}\n\n".utf8),
            Data("data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"slow\"},\"finish_reason\":null}]}\n\n".utf8),
            Data("data: {\"choices\":[{\"index\":0,\"delta\":{},\"finish_reason\":\"stop\"}]}\n\n".utf8),
            Data("data: [DONE]\n\n".utf8)
        ]
        let server = try AdversarialSocketServer(plan: .slowFrames(frames, interval: 0.18))
        let (result, completedInTime, elapsed) = await collect(from: server)

        #expect(completedInTime, "Slow frame delivery must stay inside the hard deadline.")
        #expect(elapsed >= 0.45, "The fixture must preserve its separated frame cadence.")
        #expect(result.error == nil)
        #expect(receivedBody(in: result.events) == frames.reduce(into: Data()) { $0.append($1) })
    }

    /// Starts one bounded production transport request against a synthetic loopback peer.
    private func collect(from server: AdversarialSocketServer) async -> (result: AdversarialStreamResult, completedInTime: Bool, elapsed: TimeInterval) {
        let request = StreamRequest(
            url: URL(string: "http://127.0.0.1:\(server.port)/v1/chat/completions")!,
            method: "POST",
            headers: ["Content-Type": "application/json", "Accept": "text/event-stream"],
            body: Data("{\"stream\":true}".utf8),
            firstByteTimeout: 1.5,
            idleTimeout: 0.9,
            totalTimeout: 3,
            maxBodyBytes: 4_096,
            redirectPolicy: .reject
        )
        let transportHandle = EphemeralStreamTransport().start(request)
        let startedAt = ProcessInfo.processInfo.systemUptime
        let collecting = Task { await Self.collect(transportHandle) }
        let collected = await Self.collectWithinHardLimit(collecting, handle: transportHandle)
        let elapsed = ProcessInfo.processInfo.systemUptime - startedAt
        let result = collected ?? AdversarialStreamResult(events: [], error: .connection("hard-deadline"))
        return (result, collected != nil, elapsed)
    }

    /// Collects transport events and captures typed failures for assertions.
    private static func collect(_ handle: StreamHandle) async -> AdversarialStreamResult {
        var events: [StreamEvent] = []
        do {
            for try await event in handle.events { events.append(event) }
            return AdversarialStreamResult(events: events, error: nil)
        } catch let error as TransportError {
            return AdversarialStreamResult(events: events, error: error)
        } catch {
            return AdversarialStreamResult(events: events, error: .connection("unexpected-error"))
        }
    }

    /// Waits for the transport result up to a hard deadline, cancelling without an unbounded join.
    private static func collectWithinHardLimit(
        _ collecting: Task<AdversarialStreamResult, Never>,
        handle: StreamHandle
    ) async -> AdversarialStreamResult? {
        await withCheckedContinuation { continuation in
            let race = AdversarialStreamRace(continuation)
            let timeout = DispatchWorkItem {
                handle.cancel()
                collecting.cancel()
                race.resolve(nil)
            }
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 4.5, execute: timeout)
            Task {
                let result = await collecting.value
                timeout.cancel()
                race.resolve(result)
            }
        }
    }

    /// Joins body bytes in the exact order emitted by the transport.
    private func receivedBody(in events: [StreamEvent]) -> Data {
        events.reduce(into: Data()) { result, event in
            if case .bytes(let data) = event { result.append(data) }
        }
    }
}

/// Stores sanitized monotonic diagnostics for one HTTP/1.1 socket test.
private final class SocketEventTimeline: @unchecked Sendable {
    private let origin = ProcessInfo.processInfo.systemUptime
    private let lock = NSLock()
    private var entries: [(TimeInterval, String)] = []

    /// Adds one event with its offset from the test's monotonic origin.
    func record(_ event: String) {
        let elapsed = ProcessInfo.processInfo.systemUptime - origin
        lock.withLock { entries.append((elapsed, event)) }
    }

    /// Formats a stable chronological snapshot without response content or endpoints.
    func snapshot() -> String {
        lock.withLock {
            entries.sorted { $0.0 < $1.0 }.map {
                String(format: "+%.6fs %@", $0.0, $0.1)
            }.joined(separator: "\n")
        }
    }
}

/// Instruments production URLSession events while preserving the original stream contract.
private struct TimelineStreamTransport: StreamTransport {
    let timeline: SocketEventTimeline

    /// Starts the real ephemeral transport and wraps only its observable events.
    func start(_ request: StreamRequest) -> StreamHandle {
        timeline.record("client.request-submitted")
        let upstream = EphemeralStreamTransport().start(request)
        return TimelineStreamHandle(upstream: upstream, timeline: timeline)
    }
}

/// Forwards one transport stream while recording headers, bytes, SSE completion and EOF.
private final class TimelineStreamHandle: StreamHandle, @unchecked Sendable {
    let events: AsyncThrowingStream<StreamEvent, any Error>
    private let upstream: StreamHandle

    /// Preserves event order and typed errors while recording bounded diagnostic metadata.
    init(upstream: StreamHandle, timeline: SocketEventTimeline) {
        self.upstream = upstream
        events = AsyncThrowingStream { continuation in
            Task.detached {
                var parser = SseParser()
                do {
                    for try await event in upstream.events {
                        switch event {
                        case .headers(let status, _):
                            timeline.record("client.headers status=\(status)")
                        case .bytes(let data):
                            timeline.record("client.body-bytes count=\(data.count)")
                            if parser.feed(data).contains(.done) { timeline.record("client.sse-done") }
                        case .eof:
                            timeline.record("client.eof")
                        }
                        continuation.yield(event)
                    }
                    timeline.record("client.stream-finished")
                    continuation.finish()
                } catch {
                    timeline.record("client.transport-error")
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    /// Cancels the production request without adding a second terminal signal.
    func cancel() { upstream.cancel() }
}

/// Defines a deterministic real-socket response framing and timing variant.
private enum AdversarialSocketPlan: Sendable {
    case chunked(Data)
    case delayedHeaders(Data, delay: TimeInterval)
    case keepAlive(Data)
    case slowFrames([Data], interval: TimeInterval)
}

/// Serves one synthetic HTTP response on an ephemeral IPv4 loopback socket.
private final class AdversarialSocketServer: @unchecked Sendable {
    private let listener: Int32
    private let plan: AdversarialSocketPlan
    private let timeline: SocketEventTimeline?
    private let closeLock = NSLock()
    private let keepAliveRelease = DispatchSemaphore(value: 0)
    private var storedResponseCloseUptime: TimeInterval?
    let port: UInt16

    /// Reports when this fixture closes its accepted TCP connection.
    var responseCloseUptime: TimeInterval? {
        closeLock.withLock { storedResponseCloseUptime }
    }

    /// Binds an ephemeral loopback port and starts serving the selected response plan.
    init(plan: AdversarialSocketPlan, timeline: SocketEventTimeline? = nil) throws {
        self.plan = plan
        self.timeline = timeline
        let descriptor = Darwin.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard descriptor >= 0 else { throw AdversarialSocketFailure.systemCall("socket") }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let bindResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0, Darwin.listen(descriptor, 1) == 0 else {
            Darwin.close(descriptor)
            throw AdversarialSocketFailure.systemCall("bind-listen")
        }
        var boundAddress = sockaddr_in()
        var addressLength = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &boundAddress) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.getsockname(descriptor, $0, &addressLength)
            }
        }
        guard nameResult == 0 else {
            Darwin.close(descriptor)
            throw AdversarialSocketFailure.systemCall("getsockname")
        }
        listener = descriptor
        port = UInt16(bigEndian: boundAddress.sin_port)
        DispatchQueue.global(qos: .userInitiated).async { [self] in serve() }
    }

    /// Releases a keep-alive peer after the coordinator's completion assertion has run.
    func releaseKeepAlive() {
        keepAliveRelease.signal()
    }

    /// Accepts one request, emits the selected framing, then closes both sockets.
    private func serve() {
        let client = Darwin.accept(listener, nil, nil)
        guard client >= 0 else { Darwin.close(listener); return }
        var noSignal: Int32 = 1
        _ = setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
        readRequestHeaders(from: client)
        switch plan {
        case .chunked(let body):
            sendHeader("Transfer-Encoding: chunked\r\nConnection: close\r\n", to: client)
            sendChunked(body, to: client)
        case .delayedHeaders(let body, let delay):
            Thread.sleep(forTimeInterval: delay)
            sendHeader("Content-Length: \(body.count)\r\nConnection: close\r\n", to: client)
            sendAll(body, to: client)
        case .keepAlive(let body):
            sendHeader("Transfer-Encoding: chunked\r\nConnection: keep-alive\r\n", to: client)
            timeline?.record("socket.body-write-start bytes=\(body.count)")
            sendChunked(body, to: client, firstBodyWriteEvent: "socket.first-body-byte-written")
            timeline?.record("socket.body-write-complete bytes=\(body.count)")
            timeline?.record("socket.keepalive-held-open")
            _ = keepAliveRelease.wait(timeout: .now() + 4.5)
            timeline?.record("socket.keepalive-release")
        case .slowFrames(let frames, let interval):
            let bodySize = frames.reduce(0) { $0 + $1.count }
            sendHeader("Content-Length: \(bodySize)\r\nConnection: close\r\n", to: client)
            for (index, frame) in frames.enumerated() {
                sendAll(frame, to: client)
                if index + 1 < frames.count { Thread.sleep(forTimeInterval: interval) }
            }
        }
        _ = Darwin.shutdown(client, SHUT_RDWR)
        Darwin.close(client)
        Darwin.close(listener)
        timeline?.record("socket.peer-closed")
        closeLock.withLock { storedResponseCloseUptime = ProcessInfo.processInfo.systemUptime }
    }

    /// Sends a valid HTTP/1.1 event-stream response header with caller-selected framing fields.
    private func sendHeader(_ framingHeaders: String, to client: Int32) {
        let head = Data(("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-store\r\n" +
                        framingHeaders + "\r\n").utf8)
        sendAll(head, to: client, firstWriteEvent: "socket.first-header-byte-written")
    }

    /// Reads through the end of request headers before sending a response.
    private func readRequestHeaders(from client: Int32) {
        let separator = Data("\r\n\r\n".utf8)
        var request = Data()
        var buffer = [UInt8](repeating: 0, count: 2_048)
        while request.range(of: separator) == nil {
            let count = recv(client, &buffer, buffer.count, 0)
            guard count > 0 else { return }
            if request.isEmpty { timeline?.record("socket.request-write-observed bytes=\(count)") }
            request.append(contentsOf: buffer.prefix(count))
        }
    }

    /// Writes a chunked HTTP body with deliberately irregular 13-byte boundaries.
    private func sendChunked(_ body: Data, to client: Int32, firstBodyWriteEvent: String? = nil) {
        var offset = 0
        var isFirstBodyChunk = true
        while offset < body.count {
            let end = min(offset + 13, body.count)
            let chunk = body.subdata(in: offset..<end)
            sendAll(Data("\(String(chunk.count, radix: 16))\r\n".utf8), to: client)
            sendAll(chunk, to: client, firstWriteEvent: isFirstBodyChunk ? firstBodyWriteEvent : nil)
            isFirstBodyChunk = false
            sendAll(Data("\r\n".utf8), to: client)
            offset = end
        }
        sendAll(Data("0\r\n\r\n".utf8), to: client)
    }

    /// Sends all supplied bytes and timestamps the first successful write when requested.
    private func sendAll(_ data: Data, to client: Int32, firstWriteEvent: String? = nil) {
        var offset = 0
        while offset < data.count {
            let sent = data.withUnsafeBytes { bytes in
                Darwin.send(client, bytes.baseAddress!.advanced(by: offset), data.count - offset, 0)
            }
            guard sent > 0 else { return }
            if offset == 0, let firstWriteEvent { timeline?.record(firstWriteEvent) }
            offset += sent
        }
    }
}

/// Identifies local socket setup failures without including endpoint details.
private enum AdversarialSocketFailure: Error {
    case systemCall(String)
}

/// Captures transport events and a typed transport failure.
private struct AdversarialStreamResult: Sendable {
    let events: [StreamEvent]
    let error: TransportError?
}

/// Resolves one result/deadline race without waiting for a cancelled stream task to join.
private final class AdversarialStreamRace: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<AdversarialStreamResult?, Never>?

    /// Stores the one continuation that either transport completion or the deadline can resume.
    init(_ continuation: CheckedContinuation<AdversarialStreamResult?, Never>) {
        self.continuation = continuation
    }

    /// Resumes the waiting test exactly once with the result or a deadline marker.
    func resolve(_ result: AdversarialStreamResult?) {
        let continuation = lock.withLock {
            let current = self.continuation
            self.continuation = nil
            return current
        }
        continuation?.resume(returning: result)
    }
}

/// Captures RequestCoordinator streaming text and terminal outcome for a socket test.
@MainActor
private final class AdversarialOperationObserver: OperationObserver {
    private let timeline: SocketEventTimeline
    private(set) var outcomes: [OperationOutcome] = []
    private(set) var answerFragments: [String] = []

    /// Creates an observer that records callback timing without retaining private content.
    init(timeline: SocketEventTimeline) { self.timeline = timeline }

    /// Captures the coordinator's streaming transition without adding test-side work.
    func didBeginStreaming(handle: OperationHandle) { timeline.record("coordinator.did-begin-streaming") }

    /// Records answer text while discarding absent thought fragments.
    func didAppend(handle: OperationHandle, thought: String?, answer: String?) {
        if let answer, !answer.isEmpty {
            answerFragments.append(answer)
            timeline.record("coordinator.did-append-answer")
        }
    }

    /// Captures the coordinator's terminal transition.
    func didFinish(handle: OperationHandle, outcome: OperationOutcome) {
        outcomes.append(outcome)
        timeline.record("coordinator.did-finish")
    }

    /// Joins answer fragments in delivery order.
    var answerText: String { answerFragments.joined() }
}
