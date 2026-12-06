// RequestCoordinatorTests.swift — observable lifecycle, resource and protocol checks for request execution.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat

/// Exercises RequestCoordinator through its OperationEngine callbacks and scripted transports.
@Suite(.serialized)
@MainActor
struct RequestCoordinatorTests {
    /// Streams split UTF-8/JSON/SSE input, extracts a split thought marker and synthesizes [DONE] completion.
    @Test func testStreamingThoughtSplitAndDoneSynthesis() async throws {
        let body = [
            "data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"Привет <thi\"},\"finish_reason\":null}]}\r\n\r\n",
            ": keepalive\r\n\r\n",
            "data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"nk>секрет\"},\"finish_reason\":null}]}\r\n\r\n",
            "data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"</think>мир\"},\"finish_reason\":null}]}\r\n\r\n",
            "data: {\"choices\":[],\"usage\":{\"completion_tokens\":1}}\r\n\r\n",
            "data: [DONE]\r\n\r\n"
        ].joined()
        let bytes = Data(body.utf8)
        let utf8Range = try #require(bytes.range(of: Data("Привет".utf8)))
        let delimiterRange = try #require(bytes.range(of: Data("\r\n\r\n".utf8)))
        let utf8Offset = bytes.distance(from: bytes.startIndex, to: utf8Range.lowerBound)
        let delimiterOffset = bytes.distance(from: bytes.startIndex, to: delimiterRange.lowerBound)
        let chunks = ScriptedTransport.chunks(bytes, splitAt: [utf8Offset + 2, delimiterOffset + 2, 31, 127])
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: chunks))
        let budget = MemoryBudget()
        let coordinator = RequestCoordinator(transport: transport, assetTransfer: nil, budget: budget)
        let observer = RecordingOperationObserver()
        let handle = Self.handle(thoughtProfile: ThoughtProfile(
            mode: .markers, nativeFieldPaths: [],
            markerPairs: [MarkerPair(open: "<think>", close: "</think>")]
        ))

        coordinator.start(handle: handle, observer: observer)
        #expect(await Self.waitForTerminal(observer))
        #expect(observer.beginCount == 1)
        #expect(observer.answerText == "Привет мир")
        #expect(observer.thoughtText == "секрет")
        guard case .completed(let reason) = try #require(observer.outcomes.first) else {
            Issue.record("Expected a completed operation")
            return
        }
        #expect(reason == "stop")
        #expect(observer.outcomes.count == 1)
        #expect(transport.requests.first?.url.absoluteString == "https://api.example.invalid/v1/chat/completions")
        #expect(transport.requests.first?.maxBodyBytes == Limits.chatSSEBodyMaxBytes)
        #expect(await budget.reservedBytes == 0)
    }

    /// Prefill role/empty/comment and declared keepalive frames never enter either transcript channel.
    @Test func testPrefillHeartbeatsDoNotCreateTranscriptContent() async throws {
        let wire = ": heartbeat\n\n" +
            "data: {\"model\":\"keepalive\",\"choices\":[]}\n\n" +
            "data: {\"choices\":[{\"index\":0,\"delta\":{\"role\":\"assistant\",\"content\":\"\"},\"finish_reason\":null}]}\n\n" +
            "data: {\"choices\":[{\"index\":0,\"delta\":{\"reasoning_content\":\"Compute.\"}}]}\n\n" +
            (try Self.contentEvent("221")) + "data: [DONE]\n\n"
        let chunks = ScriptedTransport.chunks(Data(wire.utf8), splitAt: [1, 17, 83, 150])
        let coordinator = RequestCoordinator(transport: ScriptedTransport(response: CoordinatorScriptedResponse(chunks: chunks)), assetTransfer: nil)
        let observer = RecordingOperationObserver()
        coordinator.start(handle: Self.handle(), observer: observer)
        #expect(await Self.waitForTerminal(observer))
        #expect(observer.answerText == "221")
        #expect(observer.thoughtText == "Compute.")
        #expect(observer.beginCount == 1)
        #expect(observer.outcomes.count == 1)
    }

    /// Accepts EOF after a finish_reason and reports [DONE]-less normal completion.
    @Test func testFinishReasonAllowsEOFWithoutDone() async throws {
        let event = Self.chatEvent(delta: #""#, finish: "stop")
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: [CoordinatorScriptedChunk(data: Data(event.utf8))]))
        let observer = RecordingOperationObserver()
        let coordinator = RequestCoordinator(transport: transport, assetTransfer: nil)

        coordinator.start(handle: Self.handle(), observer: observer)
        #expect(await Self.waitForTerminal(observer))
        #expect(observer.beginCount == 1)
        guard case .completed(let reason) = try #require(observer.outcomes.first) else {
            Issue.record("Expected an EOF-completed operation")
            return
        }
        #expect(reason == "stop")
    }

    /// Rejects an unfinished EOF as interrupted while retaining answer text already streamed.
    @Test func testEOFWithoutTerminalFailsAndRetainsPartial() async throws {
        let content = try Self.contentEvent("partial answer")
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(
            chunks: [CoordinatorScriptedChunk(data: Data(content.utf8))]
        ))
        let budget = MemoryBudget()
        let observer = RecordingOperationObserver()
        let coordinator = RequestCoordinator(transport: transport, assetTransfer: nil, budget: budget)

        coordinator.start(handle: Self.handle(), observer: observer)
        #expect(await Self.waitForTerminal(observer))
        #expect(observer.answerText == "partial answer")
        guard case .failed(let notice) = try #require(observer.outcomes.first) else {
            Issue.record("Expected an EOF without finish_reason or [DONE] to fail")
            return
        }
        #expect(notice.kind == .transport("interrupted-stream"))
        #expect(await budget.reservedBytes == 0)
    }

    /// Verifies Stop before admission still terminates once and does not leave a reservation behind.
    @Test func testCancellationBeforeAdmissionReleasesBudgetExactlyOnce() async throws {
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: []))
        let budget = MemoryBudget()
        let coordinator = RequestCoordinator(transport: transport, assetTransfer: nil, budget: budget)
        let observer = RecordingOperationObserver()
        let handle = Self.handle()

        coordinator.start(handle: handle, observer: observer)
        coordinator.cancel(chatID: handle.chatID)
        #expect(await Self.waitForTerminal(observer))
        #expect(observer.outcomes.count == 1)
        guard case .stopped = try #require(observer.outcomes.first) else {
            Issue.record("Expected cancellation to report stopped")
            return
        }
        #expect(observer.beginCount == 0)
        #expect(await budget.reservedBytes == 0)
    }

    /// Cancels a live delayed stream promptly, retaining the partial answer and one stopped terminal.
    @Test func testCancellationDuringStreamingHasOneStoppedTerminal() async throws {
        let content = try Self.contentEvent("partial")
        var delayed = Data("data: [DONE]".utf8)
        delayed.append(contentsOf: [10, 10])
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: [
            CoordinatorScriptedChunk(data: Data(content.utf8)),
            CoordinatorScriptedChunk(data: delayed, delayNanoseconds: 5_000_000_000)
        ]))
        let budget = MemoryBudget()
        let coordinator = RequestCoordinator(transport: transport, assetTransfer: nil, budget: budget)
        let observer = RecordingOperationObserver()
        let handle = Self.handle()
        coordinator.start(handle: handle, observer: observer)
        #expect(await Self.waitForAnswer(observer))
        let started = ProcessInfo.processInfo.systemUptime
        coordinator.cancel(chatID: handle.chatID)
        #expect(await Self.waitForTerminal(observer))
        #expect(ProcessInfo.processInfo.systemUptime - started < 1.0)
        #expect(observer.answerText == "partial")
        #expect(observer.outcomes.count == 1)
        guard case .stopped = try #require(observer.outcomes.first) else {
            Issue.record("Expected stopped terminal after cancellation")
            return
        }
        #expect(await budget.reservedBytes == 0)
    }

    /// Rejects tool/function deltas with an actionable stable error and releases the chat reservation.
    @Test func testToolCallDeltaFailsActionably() async throws {
        let json = #"{"choices":[{"index":0,"delta":{"tool_calls":[{"index":0}]},"finish_reason":null}]}"#
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: [CoordinatorScriptedChunk(data: Data("data: \(json)\n\ndata: [DONE]\n\n".utf8))]))
        let budget = MemoryBudget()
        let observer = RecordingOperationObserver()
        let coordinator = RequestCoordinator(transport: transport, assetTransfer: nil, budget: budget)

        coordinator.start(handle: Self.handle(), observer: observer)
        #expect(await Self.waitForTerminal(observer))
        guard case .failed(let notice) = try #require(observer.outcomes.first) else {
            Issue.record("Expected unsupported tool calls to fail")
            return
        }
        #expect(notice.kind == .transport("unsupported-tools"))
        #expect(notice.message.contains("Disable tools"))
        #expect(observer.beginCount == 1)
        #expect(await budget.reservedBytes == 0)
    }

    /// Stops an answer at the decoded UTF-8 byte cap while retaining exactly its bounded prefix.
    @Test func testOversizedAnswerRetainsBoundedPartialText() async throws {
        var chunks: [CoordinatorScriptedChunk] = []
        let eventPrefix = "data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\""
        let eventSuffix = "\"},\"finish_reason\":null}]}\n\n"
        for _ in 0..<(Limits.answerTextMaxBytes / 1_000_000) {
            chunks.append(CoordinatorScriptedChunk(data: Data((eventPrefix + String(repeating: "x", count: 1_000_000) + eventSuffix).utf8)))
        }
        let remainder = Limits.answerTextMaxBytes % 1_000_000 + 1
        chunks.append(CoordinatorScriptedChunk(data: Data((eventPrefix + String(repeating: "x", count: remainder) + eventSuffix).utf8)))
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: chunks))
        let budget = MemoryBudget()
        let observer = RecordingOperationObserver()
        let coordinator = RequestCoordinator(transport: transport, assetTransfer: nil, budget: budget)

        coordinator.start(handle: Self.handle(), observer: observer)
        #expect(await Self.waitForTerminal(observer))
        #expect(observer.answerText.utf8.count == Limits.answerTextMaxBytes)
        guard case .failed(let notice) = try #require(observer.outcomes.first) else {
            Issue.record("Expected the answer text cap to fail the attempt")
            return
        }
        #expect(notice.kind == .transport("answer-too-large"))
        #expect(notice.message.contains("partial answer was retained"))
        #expect(await budget.reservedBytes == 0)
    }

    /// Delivers decoded b64_json bytes exactly once in the terminal outcome and enforces the wire cap.
    @Test func testImageBase64ResultAndWireCap() async throws {
        let imageBytes = try Self.pngFixture()
        let encoded = imageBytes.base64EncodedString()
        let response = #"{"data":[{"b64_json":"\#(encoded)"},{"b64_json":"ignored"}]}"#
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: [CoordinatorScriptedChunk(data: Data(response.utf8))]))
        let budget = MemoryBudget()
        let coordinator = RequestCoordinator(transport: transport, assetTransfer: nil, budget: budget)
        let observer = RecordingOperationObserver()
        let handle = Self.handle(kind: .image)

        coordinator.start(handle: handle, observer: observer)
        #expect(await Self.waitForTerminal(observer))
        guard case .completedImage(let deliveredBytes) = try #require(observer.outcomes.first) else {
            Issue.record("Expected image generation to deliver bytes in its terminal outcome")
            return
        }
        #expect(deliveredBytes == imageBytes)
        #expect(observer.outcomes.count == 1)
        #expect(observer.beginCount == 1)
        #expect(transport.requests.first?.maxBodyBytes == Limits.imageResponseMaxBytes)
        #expect(await budget.reservedBytes == 0)
    }

    /// Rejects an image wire body above the configured response cap before buffering or JSON parsing.
    @Test func testImageResponseCapIsEnforced() async throws {
        let oversized = Data(repeating: 0x41, count: Limits.imageResponseMaxBytes + 1)
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(
            chunks: [CoordinatorScriptedChunk(data: oversized)]
        ))
        let budget = MemoryBudget()
        let observer = RecordingOperationObserver()
        let coordinator = RequestCoordinator(transport: transport, assetTransfer: nil, budget: budget)

        coordinator.start(handle: Self.handle(kind: .image), observer: observer)
        #expect(await Self.waitForTerminal(observer))
        guard case .failed(let notice) = try #require(observer.outcomes.first) else {
            Issue.record("Expected the image response cap to reject the oversized body")
            return
        }
        #expect(notice.kind == .transport("image-response-too-large"))
        #expect(observer.beginCount == 1)
        #expect(await budget.reservedBytes == 0)
    }

    /// Fetches only a validated HTTPS image URL without forwarding provider headers and enforces the asset cap.
    @Test func testImageURLFetchUsesUnauthenticatedAssetTransfer() async throws {
        let imageBytes = try Self.pngFixture()
        let transfer = RecordingAssetTransfer(result: AssetResult(
            bytes: imageBytes, contentType: "image/png",
            finalURL: URL(string: "https://cdn.example.invalid/generated.png")!
        ))
        let response = #"{"data":[{"url":"https://cdn.example.invalid/generated.png"}]}"#
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: [CoordinatorScriptedChunk(data: Data(response.utf8))]))
        let coordinator = RequestCoordinator(transport: transport, assetTransfer: transfer)
        let observer = RecordingOperationObserver()
        let handle = Self.handle(kind: .image)

        coordinator.start(handle: handle, observer: observer)
        #expect(await Self.waitForTerminal(observer))
        guard case .completedImage(let deliveredBytes) = try #require(observer.outcomes.first) else {
            Issue.record("Expected URL image bytes in the terminal outcome")
            return
        }
        #expect(deliveredBytes == imageBytes)
        #expect(observer.outcomes.count == 1)
        #expect(transfer.request?.url.absoluteString == "https://cdn.example.invalid/generated.png")
        #expect(transfer.request?.maxBytes == Limits.perAssetMaxBytes)
        #expect(transfer.request?.maxRedirects == Limits.maxSameOriginAssetRedirects)
        #expect(transfer.request?.timeout == handle.snapshot.timeouts.total)
    }

    /// Rejects fetched generated-image bytes above the per-asset maximum even if an injected transfer misbehaves.
    @Test func testImageURLPerAssetCapIsEnforced() async throws {
        let transfer = RecordingAssetTransfer(result: AssetResult(
            bytes: Data(repeating: 0x42, count: Limits.perAssetMaxBytes + 1),
            contentType: "image/png", finalURL: URL(string: "https://cdn.example.invalid/large.png")!
        ))
        let response = #"{"data":[{"url":"https://cdn.example.invalid/large.png"}]}"#
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(
            chunks: [CoordinatorScriptedChunk(data: Data(response.utf8))]
        ))
        let budget = MemoryBudget()
        let observer = RecordingOperationObserver()
        let coordinator = RequestCoordinator(transport: transport, assetTransfer: transfer, budget: budget)
        let handle = Self.handle(kind: .image)

        coordinator.start(handle: handle, observer: observer)
        #expect(await Self.waitForTerminal(observer))
        guard case .failed(let notice) = try #require(observer.outcomes.first) else {
            Issue.record("Expected the per-asset maximum to reject fetched bytes")
            return
        }
        #expect(notice.kind == .transport("asset-too-large"))
        #expect(observer.outcomes.count == 1)
        #expect(await budget.reservedBytes == 0)
    }

    /// Fails image URL responses with a stable label if no asset transfer was injected.
    @Test func testImageURLWithoutAssetTransferFailsStably() async throws {
        let response = #"{"data":[{"url":"https://cdn.example.invalid/generated.png"}]}"#
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: [CoordinatorScriptedChunk(data: Data(response.utf8))]))
        let budget = MemoryBudget()
        let observer = RecordingOperationObserver()
        let coordinator = RequestCoordinator(transport: transport, assetTransfer: nil, budget: budget)

        coordinator.start(handle: Self.handle(kind: .image), observer: observer)
        #expect(await Self.waitForTerminal(observer))
        guard case .failed(let notice) = try #require(observer.outcomes.first) else {
            Issue.record("Expected the missing asset-transfer dependency to fail")
            return
        }
        #expect(notice.kind == .transport("asset-transfer-unavailable"))
        #expect(notice.message.contains("fetching is unavailable"))
        #expect(await budget.reservedBytes == 0)
    }

    /// Rejects an HTTPS-to-HTTP downgrade before calling the injected asset transfer.
    @Test func testImageURLRejectsInsecureDowngrade() async throws {
        let transfer = RecordingAssetTransfer(result: AssetResult(
            bytes: Data([1]), contentType: nil, finalURL: URL(string: "http://cdn.example.invalid/image.png")!
        ))
        let response = #"{"data":[{"url":"http://cdn.example.invalid/image.png"}]}"#
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: [CoordinatorScriptedChunk(data: Data(response.utf8))]))
        let observer = RecordingOperationObserver()
        let coordinator = RequestCoordinator(transport: transport, assetTransfer: transfer)

        coordinator.start(handle: Self.handle(kind: .image), observer: observer)
        #expect(await Self.waitForTerminal(observer))
        #expect(transfer.request == nil)
        guard case .failed(let notice) = try #require(observer.outcomes.first) else {
            Issue.record("Expected the insecure asset URL to fail")
            return
        }
        #expect(notice.kind == .transport("invalid-asset-url"))
    }

    /// Maps arbitrary errors to the same safe label and strips captured secrets and prompt text from HTTP errors.
    @Test func testErrorMappingIsStableAndHTTPTextIsRedacted() async throws {
        let unknown = UntrustedScriptedFailure(message: "password-not-for-display")
        let unknownTransport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: [], terminalError: unknown))
        let unknownObserver = RecordingOperationObserver()
        let coordinator = RequestCoordinator(transport: unknownTransport, assetTransfer: nil)
        coordinator.start(handle: Self.handle(), observer: unknownObserver)
        #expect(await Self.waitForTerminal(unknownObserver))
        guard case .failed(let unknownNotice) = try #require(unknownObserver.outcomes.first) else {
            Issue.record("Expected an unknown transport error to fail")
            return
        }
        #expect(unknownNotice.kind == .transport("request-failed"))
        #expect(!unknownNotice.message.contains("password-not-for-display"))

        let snapshot = Self.snapshot(body: ["messages": .array([
            .object(["role": .string("user"), "content": .string("private prompt")])
        ])], headers: ["Authorization": "Bearer synthetic-secret", "Content-Type": "application/json"])
        let httpBody = Data(#"{"error":{"message":"private prompt synthetic-secret <b>denied</b> https://cdn.example.invalid/image.png?sig=signed-query-secret"}}"#.utf8)
        let httpTransport = ScriptedTransport(response: CoordinatorScriptedResponse(
            status: 401, chunks: [], terminalError: TransportError.http(status: 401, body: httpBody)
        ))
        let httpObserver = RecordingOperationObserver()
        let httpCoordinator = RequestCoordinator(transport: httpTransport, assetTransfer: nil)
        httpCoordinator.start(handle: Self.handle(snapshot: snapshot), observer: httpObserver)
        #expect(await Self.waitForTerminal(httpObserver))
        #expect(httpObserver.beginCount == 0)
        guard case .failed(let httpNotice) = try #require(httpObserver.outcomes.first) else {
            Issue.record("Expected HTTP status failure")
            return
        }
        #expect(httpNotice.kind == .http(401, "[redacted] [redacted] denied https://cdn.example.invalid/image.png?[redacted]"))
        #expect(!httpNotice.message.contains("private prompt"))
        #expect(!httpNotice.message.contains("synthetic-secret"))
        #expect(!httpNotice.message.contains("signed-query-secret"))
    }

    /// Saturates the session budget to confirm rejection occurs before transport start and releases no borrowed token.
    @Test func testReserveFailureIsImmediateAndDoesNotStartTransport() async throws {
        let budget = MemoryBudget()
        var held: [Reservation] = []
        for _ in 0..<Limits.sessionPayloadBudgetBytes / Limits.perAssetMaxBytes {
            held.append(try await budget.reserve(kind: .image, bytes: Int64(Limits.perAssetMaxBytes)))
        }
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: []))
        let observer = RecordingOperationObserver()
        let coordinator = RequestCoordinator(transport: transport, assetTransfer: nil, budget: budget)
        coordinator.start(handle: Self.handle(), observer: observer)
        #expect(await Self.waitForTerminal(observer))
        #expect(transport.requests.isEmpty)
        guard case .failed(let notice) = try #require(observer.outcomes.first) else {
            Issue.record("Expected memory admission to fail")
            return
        }
        #expect(notice.kind == .transport("memory-budget-exceeded"))
        #expect(await budget.reservedBytes == Int64(Limits.sessionPayloadBudgetBytes))
        for reservation in held { await budget.release(reservation) }
        #expect(await budget.reservedBytes == 0)
    }

    /// Encodes a synthetic content delta through the production JSON serializer for a valid SSE fixture.
    private static func contentEvent(_ text: String) throws -> String {
        let value: JSONValue = .object(["choices": .array([
            .object([
                "index": .number(0),
                "delta": .object(["content": .string(text)]),
                "finish_reason": .null
            ])
        ])])
        let json = try JsonHelpers.data(from: value)
        return "data: " + String(decoding: json, as: UTF8.self) + "\n\n"
    }

    /// Creates a valid local PNG for image-decoder tests without network or filesystem access.
    private static func pngFixture() throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        ))
        let color = NSColor(calibratedRed: 0.2, green: 0.4, blue: 0.6, alpha: 1)
        for y in 0..<2 {
            for x in 0..<2 { bitmap.setColor(color, atX: x, y: y) }
        }
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }

    /// Builds one synthetic Chat Completions SSE event for concise lifecycle fixtures.
    private static func chatEvent(delta: String, finish: String?) -> String {
        let finishValue = finish.map { "\"\($0)\"" } ?? "null"
        return "data: {\"choices\":[{\"index\":0,\"delta\":{\(delta)},\"finish_reason\":\(finishValue)}]}\n\n"
    }

    /// Creates a chat or image operation with a fully captured request snapshot.
    private static func handle(
        kind: OperationKind = .chat,
        snapshot: RequestSnapshot? = nil,
        thoughtProfile: ThoughtProfile = .default
    ) -> OperationHandle {
        let resolved = snapshot ?? Self.snapshot(
            thoughtProfile: thoughtProfile,
            body: kind == .chat
                ? ["model": .string("synthetic-model"), "stream": .bool(true), "n": .number(1), "messages": .array([])]
                : ["model": .string("synthetic-image-model"), "prompt": .string("synthetic prompt"), "n": .number(1)],
            headers: kind == .chat
                ? ["Content-Type": "application/json", "Accept": "text/event-stream"]
                : ["Content-Type": "application/json", "Accept": "application/json"],
            modelID: kind == .chat ? "synthetic-model" : "synthetic-image-model",
            operationPath: kind == .chat ? "chat/completions" : "images/generations"
        )
        return OperationHandle(
            opToken: UUID(), generation: 0, chatID: resolved.chatID, kind: kind,
            snapshotID: resolved.id, targetMessageID: UUID(), snapshot: resolved
        )
    }

    /// Builds an immutable synthetic snapshot without credentials or live endpoints.
    private static func snapshot(
        thoughtProfile: ThoughtProfile = .default,
        body: [String: JSONValue] = ["model": .string("synthetic-model"), "stream": .bool(true), "n": .number(1), "messages": .array([])],
        headers: [String: String] = ["Content-Type": "application/json", "Accept": "text/event-stream"],
        modelID: String = "synthetic-model",
        operationPath: String = "chat/completions"
    ) -> RequestSnapshot {
        RequestSnapshot(
            id: UUID(), chatID: UUID(), opToken: UUID(), providerID: UUID(),
            modelID: modelID, baseURL: URL(string: "https://api.example.invalid/v1")!,
            operationPath: operationPath, headers: headers, body: body,
            thoughtProfile: thoughtProfile, timeouts: .init(firstByte: 30, idle: 60, total: 300),
            createdAt: Date(timeIntervalSince1970: 1)
        )
    }

    /// Waits briefly for one terminal observer callback without blocking the MainActor run loop.
    private static func waitForTerminal(_ observer: RecordingOperationObserver) async -> Bool {
        for _ in 0..<500 {
            if !observer.outcomes.isEmpty { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    /// Waits for streamed answer content before a test requests cancellation.
    private static func waitForAnswer(_ observer: RecordingOperationObserver) async -> Bool {
        for _ in 0..<200 {
            if !observer.answerText.isEmpty { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }
}

/// MainActor observer that records the contract-visible begin, append and finish callbacks.
@MainActor
private final class RecordingOperationObserver: OperationObserver {
    private(set) var beginCount = 0
    private(set) var outcomes: [OperationOutcome] = []
    private(set) var answerFragments: [String] = []
    private(set) var thoughtFragments: [String] = []

    /// Records that a successful response header started streaming or generation.
    func didBeginStreaming(handle: OperationHandle) { beginCount += 1 }

    /// Records only nonempty thought and answer fragments delivered by the engine.
    func didAppend(handle: OperationHandle, thought: String?, answer: String?) {
        if let thought, !thought.isEmpty { thoughtFragments.append(thought) }
        if let answer, !answer.isEmpty { answerFragments.append(answer) }
    }

    /// Records one terminal outcome for later observable assertions.
    func didFinish(handle: OperationHandle, outcome: OperationOutcome) { outcomes.append(outcome) }

    /// Returns all answer fragments in delivery order.
    var answerText: String { answerFragments.joined() }

    /// Returns all thought fragments in delivery order.
    var thoughtText: String { thoughtFragments.joined() }
}

/// AssetTransfer test double that records request policy and returns a fixed in-memory result.
private final class RecordingAssetTransfer: AssetTransfer, @unchecked Sendable {
    private let lock = NSLock()
    private let result: AssetResult
    private var recordedRequest: AssetRequest?

    /// Stores the result that will be returned by the next image URL fetch.
    init(result: AssetResult) { self.result = result }

    /// Returns the asset request used by the coordinator, if one was issued.
    var request: AssetRequest? {
        lock.lock(); defer { lock.unlock() }
        return recordedRequest
    }

    /// Captures a request under the lock without using synchronous locking APIs from an async context.
    private func record(_ request: AssetRequest) {
        lock.lock(); recordedRequest = request; lock.unlock()
    }

    /// Captures the unauthenticated bounded fetch request and returns synthetic bytes.
    func fetch(_ request: AssetRequest) async throws -> AssetResult {
        record(request)
        return result
    }
}

/// Arbitrary error whose description must never escape the coordinator's stable mapping.
private struct UntrustedScriptedFailure: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}
