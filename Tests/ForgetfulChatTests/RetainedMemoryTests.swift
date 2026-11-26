// RetainedMemoryTests.swift — cross-component checks for session payload accounting and cleanup.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat

/// Verifies that chat content, streamed output and decoded images share the session budget and release on reset.
@MainActor
struct RetainedMemoryTests {
    /// Builds valid local provider settings for request snapshots without creating a transport.
    private func settings(withImageProvider: Bool = false) -> AppSettings {
        var provider = ProviderConfig(name: "Synthetic chat")
        provider.models = [ModelEntry(id: "chat-model", chat: .supported)]
        provider.selectedModelID = "chat-model"
        var settings = AppSettings.initial
        settings.providers = [provider]
        if withImageProvider {
            var imageProvider = ImageProviderConfig(name: "Synthetic images")
            imageProvider.modelID = "image-model"
            imageProvider.sizes = ["1024x1024"]
            imageProvider.defaultSize = "1024x1024"
            settings.imageProvider = imageProvider
        }
        return settings
    }

    /// Creates a chat store connected to one explicitly shared budget and a deterministic in-memory engine.
    private func makeStore(
        settings: AppSettings,
        budget: MemoryBudget,
        engine: RetainedMemoryEngine
    ) -> ChatsStore {
        ChatsStore(
            requestBuilding: RequestBuilder(),
            settingsProvider: { settings },
            engine: engine,
            budget: budget
        )
    }

    /// Produces a tiny valid PNG for the same decoder used by generated-image results.
    private func png() throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        ))
        for y in 0..<2 {
            for x in 0..<2 { bitmap.setColor(.systemBlue, atX: x, y: y) }
        }
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }

    /// Confirms draft, snapshot and streamed text are retained, then Reset cancels work and releases the chat payload.
    @Test func testDraftSnapshotsStreamingAndResetShareRetainedBudget() async throws {
        let budget = MemoryBudget()
        let engine = RetainedMemoryEngine()
        let store = makeStore(settings: settings(), budget: budget, engine: engine)
        let chatID = store.newChat()
        let attachment = Attachment(
            id: UUID(),
            kind: .text(fileName: "note.txt", text: "attachment text", truncated: false),
            reservedBytes: 15
        )
        store.updateDraft(chatID: chatID) {
            $0.text = "retained draft"
            $0.attachments = [attachment]
        }
        let draftBytes = await budget.retainedBytes
        #expect(draftBytes >= Int64("retained draft".utf8.count + "attachment text".utf8.count))
        store.removeAttachment(attachment.id, chatID: chatID)
        #expect(await budget.retainedBytes < draftBytes)
        store.updateDraft(chatID: chatID) { $0.attachments = [attachment] }

        #expect(store.send(chatID: chatID) == .started)
        let handle = try #require(engine.lastHandle)
        #expect(await budget.retainedBytes > draftBytes)
        engine.append(handle, answer: "partial streamed answer")
        #expect(await budget.retainedBytes > draftBytes)

        let title = store.chats[0].title
        #expect(store.resetChat(chatID: chatID))
        #expect(engine.cancellations == [chatID])
        #expect(store.selectedChatID == chatID)
        #expect(store.chats[0].id == chatID)
        #expect(store.chats[0].title == title)
        #expect(store.chats[0].messages.isEmpty)
        #expect(store.chats[0].draft.text.isEmpty)
        #expect(store.chats[0].draft.attachments.isEmpty)
        #expect(await budget.retainedBytes == 0)
    }

    /// Confirms generated image bytes become retained payload and deletion/end-session each release them.
    @Test func testImageRetentionAndDeleteEndRelease() async throws {
        let budget = MemoryBudget()
        let engine = RetainedMemoryEngine()
        let store = makeStore(settings: settings(withImageProvider: true), budget: budget, engine: engine)
        let chatID = store.newChat()
        store.updateDraft(chatID: chatID) { $0.text = "a synthetic image prompt" }

        #expect(store.generateImage(chatID: chatID, size: nil) == .started)
        let handle = try #require(engine.lastHandle)
        engine.finish(handle, outcome: .completedImage(try png()))
        let image = try #require(store.chats[0].messages.last?.parts.compactMap { part -> ImagePart? in
            if case .image(let image) = part { image } else { nil }
        }.first)
        let retainedImageCharge = Int64(image.data.count + image.pixelWidth * image.pixelHeight * 4)
        #expect(image.data.count > 0)
        #expect(await budget.retainedBytes >= retainedImageCharge)

        store.deleteChat(chatID: chatID)
        #expect(await budget.retainedBytes == 0)
        let nextID = store.newChat()
        store.updateDraft(chatID: nextID) { $0.text = "ephemeral draft" }
        #expect(await budget.retainedBytes > 0)
        store.endSession()
        #expect(await budget.retainedBytes == 0)
        #expect(store.chats.isEmpty)
    }

    /// Confirms real image decoding completes before the validated saveable part reaches the store.
    @Test func testCoordinatorDecodesGeneratedImageBeforeStoreCommit() async throws {
        let budget = MemoryBudget()
        let transport = GatedMemoryTransport()
        let coordinator = RequestCoordinator(transport: transport, assetTransfer: nil, budget: budget)
        let engine = DecodedImageProbeEngine(coordinator: coordinator)
        let testSettings = settings(withImageProvider: true)
        let store = ChatsStore(
            requestBuilding: RequestBuilder(),
            settingsProvider: { testSettings },
            engine: engine,
            budget: budget
        )
        let chatID = store.newChat()
        store.updateDraft(chatID: chatID) { $0.text = "draw a synthetic test image" }
        #expect(store.generateImage(chatID: chatID, size: nil) == .started)

        let stream = try await waitForStream(transport)
        let encodedPNG = try png().base64EncodedString()
        let body = "{\"data\":[{\"b64_json\":\"\(encodedPNG)\"}]}"
        stream.yield(.headers(status: 200, headers: ["Content-Type": "application/json"]))
        stream.yield(.bytes(Data(body.utf8)))
        stream.yield(.eof)

        #expect(await waitForIdle(store, budget: budget))
        #expect(engine.decodedImageCallbackCount == 1)
        let imagePart = try #require(store.chats[0].messages.last?.parts.compactMap { part -> ImagePart? in
            if case .image(let image) = part { image } else { nil }
        }.first)
        #expect(imagePart.mimeType == "image/png")
        #expect(imagePart.fileExtension == "png")
        #expect(imagePart.pixelWidth == 2)
        #expect(imagePart.pixelHeight == 2)
        #expect(imagePart.data.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        #expect(await budget.retainedBytes >= Int64(imagePart.data.count))
        store.endSession()
        #expect(await budget.usedBytes == 0)
    }

    /// Verifies the real coordinator reserves the response/request peak beside retained payload and releases it at EOF.
    @Test func testCoordinatorPeakAndRetainedStreamContentShareBudget() async throws {
        let budget = MemoryBudget()
        let transport = GatedMemoryTransport()
        let coordinator = RequestCoordinator(transport: transport, assetTransfer: nil, budget: budget)
        let testSettings = settings()
        let provider = try #require(testSettings.providers.first)
        let modelID = try #require(provider.selectedModelID)
        let store = ChatsStore(
            requestBuilding: RequestBuilder(),
            settingsProvider: { testSettings },
            engine: coordinator,
            budget: budget
        )
        let chatID = store.newChat()
        store.setSelection(chatID: chatID, providerID: provider.id, modelID: modelID)
        store.updateDraft(chatID: chatID) { $0.text = "coordinator budget probe" }
        let retainedBefore = await budget.retainedBytes

        #expect(store.send(chatID: chatID) == .started)
        let stream = try await waitForStream(transport)
        let reservedDuringRequest = await budget.reservedBytes
        let usedDuringRequest = await budget.usedBytes
        #expect(reservedDuringRequest == Int64(Limits.chatSSEBodyMaxBytes + Limits.requestBodyMaxBytes))
        #expect(usedDuringRequest >= reservedDuringRequest + retainedBefore)

        stream.yield(.headers(status: 200, headers: ["Content-Type": "text/event-stream"]))
        let body = "data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"network answer\"},\"finish_reason\":\"stop\"}]}\n\ndata: [DONE]\n\n"
        stream.yield(.bytes(Data(body.utf8)))

        #expect(await waitForIdle(store, budget: budget))
        #expect(store.chats[0].messages.last?.answerText == "network answer")
        #expect(await budget.retainedBytes > retainedBefore)
        #expect(await budget.reservedBytes == 0)
        store.endSession()
        #expect(await budget.usedBytes == 0)
    }

    /// Waits for the transport to expose the stream created after memory admission.
    private func waitForStream(_ transport: GatedMemoryTransport) async throws -> GatedMemoryStream {
        for _ in 0..<200 {
            if let stream = transport.latestStream { return stream }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw TestFailure.streamDidNotStart
    }

    /// Waits until the coordinator has delivered its terminal callback and released the operation peak.
    private func waitForIdle(_ store: ChatsStore, budget: MemoryBudget) async -> Bool {
        for _ in 0..<200 {
            if store.activeOperations.isEmpty, await budget.reservedBytes == 0 { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return false
    }
}

/// MainActor operation-engine double that records callbacks without allocating transport buffers.
@MainActor
private final class RetainedMemoryEngine: OperationEngine {
    private(set) var lastHandle: OperationHandle?
    private(set) var cancellations: [UUID] = []
    private weak var observer: (any OperationObserver)?

    /// Captures one live handle and observer for deterministic callback replay.
    func start(handle: OperationHandle, observer: any OperationObserver) {
        lastHandle = handle
        self.observer = observer
    }

    /// Records cancellation for assertions about reset and stop ownership.
    func cancel(chatID: UUID) {
        cancellations.append(chatID)
    }

    /// Replays one bounded text fragment through the store's normal retention callback.
    func append(_ handle: OperationHandle, answer: String) {
        observer?.didAppend(handle: handle, thought: nil, answer: answer)
    }

    /// Replays one terminal result through the store's image decode and retention path.
    func finish(_ handle: OperationHandle, outcome: OperationOutcome) {
        observer?.didFinish(handle: handle, outcome: outcome)
    }
}

/// Bridges a real coordinator to the store while counting use of the validated-image callback.
@MainActor
private final class DecodedImageProbeEngine: OperationEngine {
    private let coordinator: RequestCoordinator
    private var forwardingObserver: DecodedImageProbeObserver?

    /// Creates a small observer probe around the real request coordinator.
    init(coordinator: RequestCoordinator) {
        self.coordinator = coordinator
    }

    /// Number of validated decoded-image callbacks observed for the most recent operation.
    var decodedImageCallbackCount: Int { forwardingObserver?.decodedImageCallbackCount ?? 0 }

    /// Starts the real coordinator through a forwarding observer that records decoded-image delivery.
    func start(handle: OperationHandle, observer: any OperationObserver) {
        let forwarding = DecodedImageProbeObserver(target: observer)
        forwardingObserver = forwarding
        coordinator.start(handle: handle, observer: forwarding)
    }

    /// Cancels the real coordinator's active operation.
    func cancel(chatID: UUID) {
        coordinator.cancel(chatID: chatID)
    }
}

/// Forwards normal callbacks unchanged and counts prevalidated image delivery.
@MainActor
private final class DecodedImageProbeObserver: OperationObserver {
    private weak var target: (any OperationObserver)?
    private(set) var decodedImageCallbackCount = 0

    /// Holds the store observer weakly so the probe does not extend chat-state lifetime.
    init(target: any OperationObserver) {
        self.target = target
    }

    /// Forwards the provider-began callback to the store.
    func didBeginStreaming(handle: OperationHandle) {
        target?.didBeginStreaming(handle: handle)
    }

    /// Forwards one text fragment to the store.
    func didAppend(handle: OperationHandle, thought: String?, answer: String?) {
        target?.didAppend(handle: handle, thought: thought, answer: answer)
    }

    /// Forwards legacy terminal outcomes unchanged.
    func didFinish(handle: OperationHandle, outcome: OperationOutcome) {
        target?.didFinish(handle: handle, outcome: outcome)
    }

    /// Counts and forwards a validated image payload to the store's no-decode commit path.
    func didFinishDecodedImage(handle: OperationHandle, image: ImagePart, originalBytes: Data) {
        decodedImageCallbackCount += 1
        target?.didFinishDecodedImage(handle: handle, image: image, originalBytes: originalBytes)
    }
}

/// Synthetic stream transport that pauses until a test yields explicit response events.
private final class GatedMemoryTransport: StreamTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var storedStream: GatedMemoryStream?

    /// Returns the started stream so a test can release it after inspecting active reservations.
    var latestStream: GatedMemoryStream? {
        lock.lock()
        defer { lock.unlock() }
        return storedStream
    }

    /// Creates a bounded in-memory handle and records it for deterministic test control.
    func start(_ request: StreamRequest) -> StreamHandle {
        let stream = GatedMemoryStream()
        lock.lock()
        storedStream = stream
        lock.unlock()
        return stream
    }
}

/// Thread-safe event stream handle used to control request completion without a live service.
private final class GatedMemoryStream: StreamHandle, @unchecked Sendable {
    private let continuationBox: MemoryStreamContinuationBox
    let events: AsyncThrowingStream<StreamEvent, any Error>

    /// Creates an empty event stream whose continuation is available to the test immediately.
    init() {
        let box = MemoryStreamContinuationBox()
        continuationBox = box
        events = AsyncThrowingStream { box.install($0) }
    }

    /// Yields one synthetic HTTP event to the coordinator's consumer.
    func yield(_ event: StreamEvent) {
        continuationBox.yield(event)
    }

    /// Finishes the stream once; coordinator cancellation and normal EOF may both call this safely.
    func cancel() {
        continuationBox.finish()
    }
}

/// Locked owner for one `AsyncThrowingStream` continuation used by the deterministic transport fixture.
private final class MemoryStreamContinuationBox: @unchecked Sendable {
    fileprivate typealias Continuation = AsyncThrowingStream<StreamEvent, any Error>.Continuation
    private let lock = NSLock()
    private var continuation: Continuation?

    /// Installs the continuation created by the stream initializer.
    func install(_ continuation: Continuation) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()
    }

    /// Yields one event while protected against concurrent cancellation.
    func yield(_ event: StreamEvent) {
        lock.lock()
        let continuation = self.continuation
        lock.unlock()
        continuation?.yield(event)
    }

    /// Detaches and finishes the continuation exactly once.
    func finish() {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.finish()
    }
}

/// Timeout returned when the controlled operation stream never reaches transport start.
private enum TestFailure: Error {
    case streamDidNotStart
}
