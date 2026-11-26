// RealTransportHangTests.swift — in-process loopback coverage for URLSession stream completion.
import Darwin
import Foundation
import Testing
@testable import ForgetfulChat

/// Exercises the production URLSession delegate against a real loopback TCP peer.
struct RealTransportHangTests {
    /// Delivers a complete, Content-Length-framed SSE response and requires one EOF within five seconds.
    @Test func testRealURLSessionCompletesAfterClosedSSEResponse() async throws {
        let body = Data((
            "data: {\"choices\":[{\"index\":0,\"delta\":{\"role\":\"assistant\"},\"finish_reason\":null}]}\n\n" +
            "data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"hello\"},\"finish_reason\":\"stop\"}]}\n\n" +
            "data: [DONE]\n\n"
        ).utf8)
        let server = try LocalSSESocketServer(body: body)
        let request = StreamRequest(
            url: URL(string: "http://127.0.0.1:\(server.port)/v1/chat/completions")!,
            method: "POST",
            headers: ["Content-Type": "application/json", "Accept": "text/event-stream"],
            body: Data("{\"stream\":true}".utf8),
            firstByteTimeout: 2,
            idleTimeout: 2,
            totalTimeout: 4,
            maxBodyBytes: 4_096,
            redirectPolicy: .reject
        )
        let handle = EphemeralStreamTransport().start(request)
        let collecting = Task { await Self.collect(handle) }
        let completedInTime = await Self.finishesWithinFiveSeconds(collecting, handle: handle)
        let result = await collecting.value

        #expect(completedInTime, "The real URLSession stream must finish after the peer closes its complete response.")
        #expect(result.error == nil)
        #expect(result.events.filter { if case .headers = $0 { true } else { false } }.count == 1)
        #expect(result.events.filter { if case .eof = $0 { true } else { false } }.count == 1)
        #expect(result.events.filter { if case .bytes = $0 { true } else { false } }.count >= 1)
        guard case .headers(status: 200, _)? = result.events.first else {
            Issue.record("Expected exactly one successful response header event first")
            return
        }
        guard case .eof? = result.events.last else {
            Issue.record("Expected exactly one EOF terminal event after the body")
            return
        }
        let receivedBody = result.events.reduce(into: Data()) { bytes, event in
            if case .bytes(let data) = event { bytes.append(data) }
        }
        #expect(receivedBody == body)
        _ = server
    }

    /// Exercises RequestCoordinator with the real socket transport through DONE, EOF, and terminal delivery.
    @Test @MainActor func testCoordinatorCompletesAfterRealClosedSSEResponse() async throws {
        let body = Data(("data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"hello\"},\"finish_reason\":\"stop\"}]}\n\n" +
                         "data: [DONE]\n\n").utf8)
        let server = try LocalSSESocketServer(body: body)
        let snapshot = RequestSnapshot(
            id: UUID(), chatID: UUID(), opToken: UUID(), providerID: UUID(),
            modelID: "synthetic-model",
            baseURL: URL(string: "http://127.0.0.1:\(server.port)/v1")!,
            operationPath: "chat/completions",
            headers: ["Content-Type": "application/json", "Accept": "text/event-stream"],
            body: ["model": .string("synthetic-model"), "stream": .bool(true), "n": .number(1), "messages": .array([])],
            thoughtProfile: .default,
            timeouts: .init(firstByte: 2, idle: 2, total: 4),
            createdAt: Date(timeIntervalSince1970: 1)
        )
        let handle = OperationHandle(
            opToken: snapshot.opToken, generation: 0, chatID: snapshot.chatID,
            kind: .chat, snapshotID: snapshot.id, targetMessageID: UUID(), snapshot: snapshot
        )
        let observer = LocalOperationObserver()
        let coordinator = RequestCoordinator(transport: EphemeralStreamTransport(), assetTransfer: nil)
        coordinator.start(handle: handle, observer: observer)
        for _ in 0..<500 {
            if !observer.outcomes.isEmpty { break }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }

        #expect(observer.outcomes.count == 1, "Coordinator must terminate after the real response completes.")
        #expect(observer.beginCount == 1)
        #expect(observer.answerText == "hello")
        guard case .completed(let reason) = observer.outcomes.first else {
            Issue.record("Expected a completed coordinator outcome after [DONE]")
            return
        }
        #expect(reason == "stop")
    }

    /// Replays the mock's complete five-frame response with production timeout values.
    @Test @MainActor func testCoordinatorCompletesAfterPriv01ShapedHTTP10Response() async throws {
        try await coordinatorCompletesAfterPriv01ShapedResponse(httpVersion: "1.0")
    }

    /// Checks the reported HTTP/1.1 framing as a separate delta candidate.
    @Test @MainActor func testCoordinatorCompletesAfterPriv01ShapedHTTP11Response() async throws {
        try await coordinatorCompletesAfterPriv01ShapedResponse(httpVersion: "1.1")
    }

    /// Uses the real coordinator and mock-shaped frames, then bounds terminal delivery from peer close.
    @MainActor
    private func coordinatorCompletesAfterPriv01ShapedResponse(httpVersion: String) async throws {
        let server = try LocalSSESocketServer(
            bodyForPort: { port in try Self.priv01Fixture(port: port) },
            httpVersion: httpVersion
        )
        let snapshot = RequestSnapshot(
            id: UUID(), chatID: UUID(), opToken: UUID(), providerID: UUID(),
            modelID: "mock-chat",
            baseURL: URL(string: "http://127.0.0.1:\(server.port)/v1")!,
            operationPath: "chat/completions",
            headers: ["Content-Type": "application/json", "Accept": "text/event-stream"],
            body: [
                "model": .string("mock-chat"), "stream": .bool(true), "n": .number(1),
                "messages": .array([.object(["role": .string("user"), "content": .string("PRIVACY_CANARY_PRIV01_CHAT1")])])
            ],
            thoughtProfile: .default,
            timeouts: .init(firstByte: 30, idle: 60, total: 300),
            createdAt: Date(timeIntervalSince1970: 1)
        )
        let handle = OperationHandle(
            opToken: snapshot.opToken, generation: 0, chatID: snapshot.chatID,
            kind: .chat, snapshotID: snapshot.id, targetMessageID: UUID(), snapshot: snapshot
        )
        let observer = LocalOperationObserver()
        let coordinator = RequestCoordinator(transport: EphemeralStreamTransport(), assetTransfer: nil)
        coordinator.start(handle: handle, observer: observer)

        let peerCloseDeadline = ProcessInfo.processInfo.systemUptime + 2
        while server.responseCloseUptime == nil && ProcessInfo.processInfo.systemUptime < peerCloseDeadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        guard let peerCloseUptime = server.responseCloseUptime else {
            coordinator.cancel(chatID: snapshot.chatID)
            Issue.record("The loopback peer did not finish its response within two seconds.")
            return
        }
        let deliveryDeadline = peerCloseUptime + 2
        while observer.outcomes.isEmpty && ProcessInfo.processInfo.systemUptime < deliveryDeadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        let deliveredInTime = !observer.outcomes.isEmpty
        if !deliveredInTime { coordinator.cancel(chatID: snapshot.chatID) }

        #expect(deliveredInTime, "RequestCoordinator did not finish within two seconds of the peer's clean close.")
        #expect(observer.outcomes.count == 1)
        #expect(observer.answerText.contains("PRIVACY_CANARY_ASSISTANT_003"))
        guard case .completed(let reason)? = observer.outcomes.first else {
            Issue.record("Expected the mock-shaped SSE stream to complete.")
            return
        }
        #expect(reason == "stop")
    }

    /// Serializes the synthetic PRIV-01 frames, including their dynamic loopback asset URLs.
    private static func priv01Fixture(port: UInt16) throws -> Data {
        let fileURL = "http://127.0.0.1:\(port)/assets/file-NEXT.txt?sig=fixed&variant=chat1"
        let imageURL = "http://127.0.0.1:\(port)/assets/img-NEXT.png?sig=fixed&variant=chat1"
        let content = "PRIVACY_CANARY_ASSISTANT_003 <thinking>PRIVACY_CANARY_TAGGED_THOUGHT_005</thinking>\n" +
            "```text\nPRIVACY_CANARY_ATTACHMENT_BYTES_008\n```\n" +
            "[PRIVACY_CANARY_FILE_BYTES_011](\(fileURL))\n" +
            "![PRIVACY_CANARY_GENERATED_IMAGE_010](\(imageURL))"
        let frames: [(delta: [String: Any], finishReason: Any)] = [
            (["reasoning_content": "PRIVACY_CANARY_NATIVE_THOUGHT_004"], NSNull()),
            (["content": content], NSNull()),
            (["image_url": ["url": imageURL]], NSNull()),
            ([:], "stop")
        ]
        var body = Data()
        for frame in frames {
            let choice: [String: Any] = [
                "index": 0,
                "delta": frame.delta,
                "finish_reason": frame.finishReason
            ]
            let payload = try JSONSerialization.data(withJSONObject: ["choices": [choice]])
            body.append(contentsOf: "data: ".utf8)
            body.append(payload)
            body.append(contentsOf: "\n\n".utf8)
        }
        body.append(contentsOf: "data: [DONE]\n\n".utf8)
        return body
    }

    /// Collects transport events and records a typed terminal failure without hanging the test.
    private static func collect(_ handle: StreamHandle) async -> LocalStreamResult {
        var events: [StreamEvent] = []
        do {
            for try await event in handle.events { events.append(event) }
            return LocalStreamResult(events: events, error: nil)
        } catch let error as TransportError {
            return LocalStreamResult(events: events, error: error)
        } catch {
            return LocalStreamResult(events: events, error: .connection("unexpected-error"))
        }
    }

    /// Races collection against a strict five-second bound and cancels the handle on timeout.
    private static func finishesWithinFiveSeconds(
        _ collecting: Task<LocalStreamResult, Never>,
        handle: StreamHandle
    ) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                _ = await collecting.value
                return true
            }
            group.addTask {
                do { try await Task.sleep(nanoseconds: 5_000_000_000) }
                catch { return true }
                return false
            }
            let didFinish = await group.next() ?? false
            if !didFinish { handle.cancel() }
            group.cancelAll()
            return didFinish
        }
    }
}

/// Holds an ephemeral loopback listener and writes one complete HTTP response.
private final class LocalSSESocketServer: @unchecked Sendable {
    private let listener: Int32
    private let closeLock = NSLock()
    private var storedResponseCloseUptime: TimeInterval?
    let port: UInt16

    /// Reports when the peer has closed the response socket using monotonic time.
    var responseCloseUptime: TimeInterval? {
        closeLock.withLock { storedResponseCloseUptime }
    }

    /// Binds port zero on IPv4 loopback and starts a single-response acceptor.
    convenience init(body: Data) throws {
        try self.init(bodyForPort: { _ in body })
    }

    /// Builds a response after binding so synthetic asset URLs can use the actual port.
    init(
        bodyForPort: @escaping @Sendable (UInt16) throws -> Data,
        httpVersion: String = "1.0"
    ) throws {
        let listenerDescriptor = Darwin.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard listenerDescriptor >= 0 else { throw LocalSocketServerError.systemCall("socket") }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let bindResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(listenerDescriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0, Darwin.listen(listenerDescriptor, 1) == 0 else {
            Darwin.close(listenerDescriptor)
            throw LocalSocketServerError.systemCall("bind/listen")
        }
        var boundAddress = sockaddr_in()
        var addressLength = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &boundAddress) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.getsockname(listenerDescriptor, $0, &addressLength)
            }
        }
        guard nameResult == 0 else {
            Darwin.close(listenerDescriptor)
            throw LocalSocketServerError.systemCall("getsockname")
        }
        let boundPort = UInt16(bigEndian: boundAddress.sin_port)
        let body: Data
        do {
            body = try bodyForPort(boundPort)
        } catch {
            Darwin.close(listenerDescriptor)
            throw error
        }
        listener = listenerDescriptor
        port = boundPort
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            serve(body: body, httpVersion: httpVersion)
        }
    }

    /// Accepts one request, writes a length-framed SSE response and closes the peer socket.
    private func serve(body: Data, httpVersion: String) {
        let client = Darwin.accept(listener, nil, nil)
        guard client >= 0 else { Darwin.close(listener); return }
        var noSigPipe: Int32 = 1
        _ = setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
        readRequest(from: client)
        let connectionHeader = httpVersion == "1.1" ? "Connection: close\r\n" : ""
        let head = Data((
            "HTTP/\(httpVersion) 200 OK\r\n" +
            "Content-Type: text/event-stream\r\n" +
            "Cache-Control: no-store\r\n" +
            "Content-Length: \(body.count)\r\n" +
            connectionHeader + "\r\n"
        ).utf8)
        send(head, to: client)
        send(body, to: client)
        _ = Darwin.shutdown(client, SHUT_RDWR)
        Darwin.close(client)
        Darwin.close(listener)
        closeLock.withLock { storedResponseCloseUptime = ProcessInfo.processInfo.systemUptime }
    }

    /// Reads HTTP request headers and the declared request body before responding.
    private func readRequest(from client: Int32) {
        let separator = Data("\r\n\r\n".utf8)
        var request = Data()
        var buffer = [UInt8](repeating: 0, count: 2_048)
        var expectedCount: Int?
        while expectedCount.map({ request.count < $0 }) ?? true {
            let count = recv(client, &buffer, buffer.count, 0)
            guard count > 0 else { return }
            request.append(contentsOf: buffer.prefix(count))
            if expectedCount == nil, let range = request.range(of: separator) {
                let header = String(decoding: request[..<range.lowerBound], as: UTF8.self)
                let contentLength = header.split(separator: "\n").compactMap { line -> Int? in
                    let parts = line.split(separator: ":", maxSplits: 1)
                    guard parts.count == 2, parts[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "content-length" else { return nil }
                    return Int(parts[1].trimmingCharacters(in: .whitespacesAndNewlines))
                }.first ?? 0
                expectedCount = range.upperBound + contentLength
            }
        }
    }

    /// Sends all bytes, tolerating short writes on the stream socket.
    private func send(_ data: Data, to client: Int32) {
        var offset = 0
        while offset < data.count {
            let sent = data.withUnsafeBytes { bytes in
                Darwin.send(client, bytes.baseAddress!.advanced(by: offset), data.count - offset, 0)
            }
            guard sent > 0 else { return }
            offset += sent
        }
    }
}

/// Identifies local fixture setup failures without including endpoint data.
private enum LocalSocketServerError: Error {
    case systemCall(String)
}

/// Captures the ordered event sequence and an optional transport error.
private struct LocalStreamResult: Sendable {
    let events: [StreamEvent]
    let error: TransportError?
}

/// Records coordinator lifecycle and streamed text for the real-socket integration test.
@MainActor
private final class LocalOperationObserver: OperationObserver {
    private(set) var beginCount = 0
    private(set) var outcomes: [OperationOutcome] = []
    private(set) var answerFragments: [String] = []

    /// Records the successful-response transition exactly once.
    func didBeginStreaming(handle: OperationHandle) { beginCount += 1 }

    /// Stores answer fragments while ignoring any absent thought fragments.
    func didAppend(handle: OperationHandle, thought: String?, answer: String?) {
        if let answer, !answer.isEmpty { answerFragments.append(answer) }
    }

    /// Captures the terminal result emitted by RequestCoordinator.
    func didFinish(handle: OperationHandle, outcome: OperationOutcome) { outcomes.append(outcome) }

    /// Joins received answer text in delivery order.
    var answerText: String { answerFragments.joined() }
}
