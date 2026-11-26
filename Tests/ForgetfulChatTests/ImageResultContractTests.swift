// ImageResultContractTests.swift — protocol-visible image terminal outcomes and one-shot store presentation checks.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat

/// Verifies generated image bytes travel once through the OperationEngine contract, decode for presentation, and are consumed by the store.
@Suite(.serialized)
@MainActor
struct ImageResultContractTests {
    /// Delivers b64_json bytes through an OperationEngine existential exactly once.
    @Test func testBase64ImageBytesAreDeliveredThroughEngineExistential() async throws {
        let imageBytes = try Self.pngFixture()
        let body = Self.imageResponse(base64: imageBytes.base64EncodedString())
        let transport = Self.transport(body: body)
        let coordinator = RequestCoordinator(transport: transport, assetTransfer: nil)
        let engine: any OperationEngine = coordinator
        let observer = ContractObserver()
        let handle = Self.handle(kind: .image)

        engine.start(handle: handle, observer: observer)
        #expect(await Self.waitForOneTerminal(observer))
        guard case .completedImage(let deliveredBytes) = try #require(observer.outcomes.first) else {
            Issue.record("Expected image bytes in the protocol-visible terminal outcome")
            return
        }
        #expect(deliveredBytes == imageBytes)
        #expect(observer.outcomes.count == 1)
        #expect(observer.beginCount == 1)
    }

    /// Delivers URL-fetched image bytes through the same engine existential contract.
    @Test func testURLImageBytesAreDeliveredThroughEngineExistential() async throws {
        let imageBytes = try Self.pngFixture()
        let url = URL(string: "https://cdn.example.invalid/generated.png")!
        let body = Data(#"{"data":[{"url":"https://cdn.example.invalid/generated.png"}]}"#.utf8)
        let transfer = FixedAssetTransfer(result: AssetResult(bytes: imageBytes, contentType: "image/png", finalURL: url))
        let coordinator = RequestCoordinator(transport: Self.transport(body: body), assetTransfer: transfer)
        let engine: any OperationEngine = coordinator
        let observer = ContractObserver()

        engine.start(handle: Self.handle(kind: .image), observer: observer)
        #expect(await Self.waitForOneTerminal(observer))
        guard case .completedImage(let deliveredBytes) = try #require(observer.outcomes.first) else {
            Issue.record("Expected fetched image bytes in the terminal outcome")
            return
        }
        #expect(deliveredBytes == imageBytes)
        #expect(observer.outcomes.count == 1)
        #expect(transfer.request?.url == url)
    }

    /// Confirms Stop requested immediately after start returns a byte-free stopped terminal outcome.
    @Test func testStopBeforeImageWorkProducesStoppedOutcomeWithoutBytes() async throws {
        let observer = ContractObserver()
        let coordinator = RequestCoordinator(
            transport: Self.transport(body: Self.imageResponse(base64: Data([1]).base64EncodedString())),
            assetTransfer: nil
        )
        let engine: any OperationEngine = coordinator
        let handle = Self.handle(kind: .image)

        engine.start(handle: handle, observer: observer)
        engine.cancel(chatID: handle.chatID)
        #expect(await Self.waitForOneTerminal(observer))
        guard case .stopped = try #require(observer.outcomes.first) else {
            Issue.record("Expected cancellation to win with a byte-free stopped outcome")
            return
        }
        #expect(observer.outcomes.count == 1)
    }

    /// Confirms Stop during delayed image response consumption drops any eventual bytes.
    @Test func testStopDuringImageGenerationProducesStoppedOutcomeWithoutBytes() async throws {
        let body = Self.imageResponse(base64: Data([2]).base64EncodedString())
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(
            chunks: [CoordinatorScriptedChunk(data: body, delayNanoseconds: 1_000_000_000)]
        ))
        let coordinator = RequestCoordinator(transport: transport, assetTransfer: nil)
        let observer = ContractObserver()
        let handle = Self.handle(kind: .image)
        let engine: any OperationEngine = coordinator

        engine.start(handle: handle, observer: observer)
        #expect(await Self.waitForBegin(observer))
        engine.cancel(chatID: handle.chatID)
        #expect(await Self.waitForOneTerminal(observer))
        guard case .stopped = try #require(observer.outcomes.first) else {
            Issue.record("Expected cancellation during generation to discard image bytes")
            return
        }
        #expect(observer.outcomes.count == 1)
    }

    /// Rejects malformed, missing and over-cap image results as one byte-free failed terminal outcome each.
    @Test func testInvalidMissingAndOversizedImagePayloadsFailWithoutBytes() async throws {
        let malformed = try await Self.runImage(body: Data("not-json".utf8))
        #expect(malformed.count == 1)
        if case .failed = malformed[0] {} else { Issue.record("Malformed image JSON must fail") }

        let missing = try await Self.runImage(body: Data(#"{"data":[]}"#.utf8))
        #expect(missing.count == 1)
        if case .failed = missing[0] {} else { Issue.record("Missing image payload must fail") }

        let assetURL = URL(string: "https://cdn.example.invalid/oversized.png")!
        let urlBody = Data(#"{"data":[{"url":"https://cdn.example.invalid/oversized.png"}]}"#.utf8)
        let oversizedTransfer = FixedAssetTransfer(result: AssetResult(
            bytes: Data(repeating: 0x53, count: Limits.perAssetMaxBytes + 1),
            contentType: "image/png",
            finalURL: assetURL
        ))
        let oversized = try await Self.runImage(body: urlBody, transfer: oversizedTransfer)
        #expect(oversized.count == 1)
        guard case .failed(let notice) = try #require(oversized.first) else {
            Issue.record("Oversized image bytes must fail without carrying a payload")
            return
        }
        #expect(notice.kind == .transport("asset-too-large"))
    }

    /// Preserves chat finish-reason completion as a distinct outcome with no image bytes.
    @Test func testChatCompletionRemainsCompletedFinishReason() async throws {
        let event = String(decoding: try JSONSerialization.data(withJSONObject: ["choices": [["index": 0, "delta": [String: String](), "finish_reason": "length"]]]), as: UTF8.self)
        let body = Data("data: \(event)\n\n".utf8)
        let coordinator = RequestCoordinator(transport: Self.transport(body: body), assetTransfer: nil)
        let engine: any OperationEngine = coordinator
        let observer = ContractObserver()

        engine.start(handle: Self.handle(kind: .chat), observer: observer)
        #expect(await Self.waitForOneTerminal(observer))
        guard case .completed(let reason) = try #require(observer.outcomes.first) else {
            Issue.record("Expected the chat finish reason to remain a completed outcome")
            return
        }
        #expect(reason == "length")
        #expect(observer.outcomes.count == 1)
    }

    /// Decodes valid image bytes for presentation, rejects invalid bytes, and verifies one-shot ownership cleanup.
    @Test func testStoreDecodesImageResultsAndClearsOneShotOwnership() throws {
        let (store, engine, chatID) = Self.makeStore()
        let imageBytes = try Self.pngFixture()
        let completedMessage = try Self.startAndCompleteImage(
            store: store, engine: engine, chatID: chatID, bytes: imageBytes
        )
        if case .completed = completedMessage.state {} else {
            Issue.record("A valid PNG terminal result should complete its target message")
        }
        let images = Self.imageParts(in: completedMessage)
        #expect(images.count == 1)
        #expect(images.first?.data == imageBytes)
        let afterValidTerminal = try Self.retainedImageBytes(in: store)
        #expect(afterValidTerminal.isEmpty)
        store.deleteChat(chatID: chatID)
        let afterDelete = try Self.retainedImageBytes(in: store)
        #expect(afterDelete.isEmpty)

        let (invalidStore, invalidEngine, invalidChatID) = Self.makeStore()
        let invalidMessage = try Self.startAndCompleteImage(
            store: invalidStore, engine: invalidEngine, chatID: invalidChatID,
            bytes: Data("not image bytes".utf8)
        )
        if case .failed = invalidMessage.state {} else {
            Issue.record("Invalid image bytes should fail their target message")
        }
        #expect(Self.imageParts(in: invalidMessage).isEmpty)
        #expect(invalidMessage.error?.message == "The generated file is not a supported image.")
        #expect(invalidMessage.error?.kind == .transport("image-decode"))
        let afterInvalidTerminal = try Self.retainedImageBytes(in: invalidStore)
        #expect(afterInvalidTerminal.isEmpty)
        invalidStore.endSession()
        let afterSessionEnd = try Self.retainedImageBytes(in: invalidStore)
        #expect(afterSessionEnd.isEmpty)
    }

    /// Starts and completes an image request through the store, returning its target message for contract assertions.
    private static func startAndCompleteImage(
        store: ChatsStore,
        engine: CompletingOperationEngine,
        chatID: UUID,
        bytes: Data
    ) throws -> Message {
        store.updateDraft(chatID: chatID) { $0.text = "synthetic prompt" }
        #expect(store.generateImage(chatID: chatID, size: nil) == .started)
        let handle = try #require(engine.startedHandle)
        #expect(handle.kind == .image)
        engine.completeImage(bytes)
        return try #require(
            store.chats.first(where: { $0.id == chatID })?.messages.first(where: { $0.id == handle.targetMessageID })
        )
    }

    /// Builds synthetic chat/image settings and a store whose engine is held through the protocol existential.
    private static func makeStore() -> (ChatsStore, CompletingOperationEngine, UUID) {
        var settings = AppSettings.initial
        var provider = ProviderConfig(id: UUID(), name: "Synthetic")
        provider.models = [ModelEntry(id: "synthetic-model", chat: .supported)]
        settings.providers = [provider]
        var imageProvider = ImageProviderConfig(name: "Synthetic image")
        imageProvider.modelID = "synthetic-image-model"
        imageProvider.sizes = ["1024x1024"]
        imageProvider.defaultSize = "1024x1024"
        settings.imageProvider = imageProvider
        let engine = CompletingOperationEngine()
        let store = ChatsStore(
            requestBuilding: ContractRequestBuilder(),
            settingsProvider: { settings },
            engine: engine
        )
        return (store, engine, store.newChat())
    }

    /// Encodes a deterministic valid PNG so store presentation can be compared with its exact source bytes.
    private static func pngFixture() throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        ))
        let color = NSColor(calibratedRed: 0.4, green: 0.6, blue: 0.8, alpha: 1)
        for y in 0..<2 {
            for x in 0..<2 { bitmap.setColor(color, atX: x, y: y) }
        }
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }

    /// Selects image parts from a message without requiring storage details beyond the public enum case.
    private static func imageParts(in message: Message) -> [ImagePart] {
        message.parts.compactMap { if case .image(let image) = $0 { image } else { nil } }
    }

    /// Reads the private one-shot byte table for cleanup assertions and fails if the observed slot disappears.
    private static func retainedImageBytes(in store: ChatsStore) throws -> [UUID: Data] {
        try #require(
            Mirror(reflecting: store).children.first(where: { $0.label == "completedImageBytesByMessageID" })?.value as? [UUID: Data]
        )
    }

    /// Runs one image response through a protocol-typed engine and returns its terminal outcomes.
    private static func runImage(body: Data, transfer: (any AssetTransfer)? = nil) async throws -> [OperationOutcome] {
        let coordinator = RequestCoordinator(transport: Self.transport(body: body), assetTransfer: transfer)
        let engine: any OperationEngine = coordinator
        let observer = ContractObserver()
        engine.start(handle: Self.handle(kind: .image), observer: observer)
        #expect(await Self.waitForOneTerminal(observer))
        return observer.outcomes
    }

    /// Creates a deterministic transport that emits the supplied synthetic body once.
    private static func transport(body: Data) -> ScriptedTransport {
        ScriptedTransport(response: CoordinatorScriptedResponse(chunks: [CoordinatorScriptedChunk(data: body)]))
    }

    /// Creates one operation handle and immutable request snapshot with matching identity.
    private static func handle(kind: OperationKind) -> OperationHandle {
        let chatID = UUID()
        let opToken = UUID()
        let isImage = kind == .image
        let snapshot = RequestSnapshot(
            id: UUID(), chatID: chatID, opToken: opToken, providerID: UUID(),
            modelID: isImage ? "synthetic-image-model" : "synthetic-model",
            baseURL: URL(string: "https://api.example.invalid/v1")!,
            operationPath: isImage ? "images/generations" : "chat/completions",
            headers: ["Content-Type": "application/json", "Accept": isImage ? "application/json" : "text/event-stream"],
            body: isImage
                ? ["model": .string("synthetic-image-model"), "prompt": .string("synthetic prompt"), "n": .number(1)]
                : ["model": .string("synthetic-model"), "stream": .bool(true), "n": .number(1), "messages": .array([])],
            thoughtProfile: .default,
            timeouts: .init(firstByte: 30, idle: 60, total: 300),
            createdAt: Date(timeIntervalSince1970: 1)
        )
        return OperationHandle(
            opToken: opToken, generation: 0, chatID: chatID, kind: kind,
            snapshotID: snapshot.id, targetMessageID: UUID(), snapshot: snapshot
        )
    }

    /// Creates a synthetic image response containing the given base64 payload.
    private static func imageResponse(base64: String) -> Data {
        Data(#"{"data":[{"b64_json":"\#(base64)"}]}"#.utf8)
    }

    /// Waits for a terminal callback and briefly observes for an illegal duplicate.
    private static func waitForOneTerminal(_ observer: ContractObserver) async -> Bool {
        for _ in 0..<500 {
            if !observer.outcomes.isEmpty {
                try? await Task.sleep(for: .milliseconds(30))
                #expect(observer.outcomes.count == 1)
                return observer.outcomes.count == 1
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    /// Waits until successful response headers show generation has begun, before a delayed body is delivered.
    private static func waitForBegin(_ observer: ContractObserver) async -> Bool {
        for _ in 0..<500 {
            if observer.beginCount > 0 { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }
}

/// MainActor observer that records begin and exactly ordered terminal callbacks for the contract tests.
@MainActor
private final class ContractObserver: OperationObserver {
    private(set) var beginCount = 0
    private(set) var outcomes: [OperationOutcome] = []

    /// Records the successful response-header transition.
    func didBeginStreaming(handle: OperationHandle) { beginCount += 1 }

    /// Ignores fragments because image requests do not stream assistant text in this contract.
    func didAppend(handle: OperationHandle, thought: String?, answer: String?) {}

    /// Appends a terminal outcome so the tests can detect missing or duplicate delivery.
    func didFinish(handle: OperationHandle, outcome: OperationOutcome) { outcomes.append(outcome) }
}

/// AssetTransfer fixture that returns bounded synthetic bytes and records the unauthenticated request.
private final class FixedAssetTransfer: AssetTransfer, @unchecked Sendable {
    private let lock = NSLock()
    private let result: AssetResult
    private var capturedRequest: AssetRequest?

    /// Stores the deterministic synthetic fetch result.
    init(result: AssetResult) { self.result = result }

    /// Returns the captured request for URL and cap assertions.
    var request: AssetRequest? { lock.withLock { capturedRequest } }

    /// Captures the asset request and returns its synthetic result.
    func fetch(_ request: AssetRequest) async throws -> AssetResult {
        capture(request)
        return result
    }

    /// Records request state synchronously so asynchronous fetch does not directly lock a thread.
    private func capture(_ request: AssetRequest) {
        lock.withLock { capturedRequest = request }
    }
}

/// Request builder that supplies a minimal, synthetic immutable snapshot for ChatsStore lifecycle tests.
private struct ContractRequestBuilder: RequestBuilding {
    /// Creates a chat snapshot without network or filesystem side effects.
    func buildChatRequest(chat: Chat, provider: ProviderConfig, settings: AppSettings) throws -> RequestSnapshot {
        Self.snapshot(chatID: chat.id, modelID: chat.modelID ?? "synthetic-model", path: "chat/completions")
    }

    /// Creates an image snapshot for protocol completeness without implementing image UI or generation behavior.
    func buildImageRequest(chatID: UUID, prompt: String, size: String?, imageProvider: ImageProviderConfig, settings: AppSettings) throws -> RequestSnapshot {
        Self.snapshot(chatID: chatID, modelID: imageProvider.modelID, path: "images/generations")
    }

    /// Builds a deterministic provider-local request snapshot for either operation kind.
    private static func snapshot(chatID: UUID, modelID: String, path: String) -> RequestSnapshot {
        RequestSnapshot(
            id: UUID(), chatID: chatID, opToken: UUID(), providerID: UUID(), modelID: modelID,
            baseURL: URL(string: "https://api.example.invalid/v1")!, operationPath: path,
            headers: ["Content-Type": "application/json"],
            body: ["model": .string(modelID), "prompt": .string("synthetic prompt"), "n": .number(1)],
            thoughtProfile: .default, timeouts: .init(firstByte: 30, idle: 60, total: 300),
            createdAt: Date(timeIntervalSince1970: 1)
        )
    }
}

/// MainActor fake engine that captures the observer and drives one explicit terminal outcome.
@MainActor
private final class CompletingOperationEngine: OperationEngine {
    private var observer: (any OperationObserver)?
    private(set) var startedHandle: OperationHandle?

    /// Captures the one started operation and its protocol observer.
    func start(handle: OperationHandle, observer: any OperationObserver) {
        startedHandle = handle
        self.observer = observer
    }

    /// No transport exists in this fixture, so cancellation has no external work to interrupt.
    func cancel(chatID: UUID) {}

    /// Delivers synthetic image bytes once through the captured observer terminal callback.
    func completeImage(_ bytes: Data) {
        guard let startedHandle else { return }
        observer?.didFinish(handle: startedHandle, outcome: .completedImage(bytes))
    }
}
