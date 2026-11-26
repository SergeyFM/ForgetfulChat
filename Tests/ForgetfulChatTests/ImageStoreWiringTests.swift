// ImageStoreWiringTests.swift — end-to-end image state, retry and context regression checks.
import AppKit
import Testing
@testable import ForgetfulChat

/// Exercises image generation through the store's request-building and operation-engine seams.
@MainActor
struct ImageStoreWiringTests {
    /// A valid synthetic image provider and chat model keep request construction local and deterministic.
    private func settings(withImageProvider enabled: Bool = true) -> AppSettings {
        var provider = ProviderConfig(name: "Synthetic chat")
        provider.models = [ModelEntry(id: "chat-model", chat: .supported)]
        provider.selectedModelID = "chat-model"
        var result = AppSettings.initial
        result.providers = [provider]
        if enabled {
            var imageProvider = ImageProviderConfig(name: "Synthetic image")
            imageProvider.modelID = "image-model"
            imageProvider.sizes = ["1024x1024", "768x768"]
            imageProvider.defaultSize = "1024x1024"
            result.imageProvider = imageProvider
        }
        return result
    }

    /// Creates a store using the production request builder and a controllable in-memory engine.
    private func makeStore(settings: AppSettings) -> (ChatsStore, RecordingImageEngine) {
        let engine = RecordingImageEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
        return (store, engine)
    }

    /// Builds a deterministic two-by-two PNG fixture without reading files or contacting a provider.
    private func png(color: NSColor) throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        ))
        for y in 0..<2 {
            for x in 0..<2 { bitmap.setColor(color, atX: x, y: y) }
        }
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }

    /// Returns image parts without requiring `MessagePart` to expose storage internals.
    private func imageParts(_ message: Message) -> [ImagePart] {
        message.parts.compactMap { if case .image(let image) = $0 { image } else { nil } }
    }

    /// Recursively collects string values from a serialized JSON value for context assertions.
    private func strings(in value: JSONValue) -> [String] {
        switch value {
        case .string(let string): [string]
        case .array(let values): values.flatMap(strings(in:))
        case .object(let values): values.values.flatMap(strings(in:))
        case .number, .bool, .null: []
        }
    }

    /// Identifies a message lifecycle state without changing the production enum's conformances.
    private func hasState(_ message: Message, _ expected: MessageState) -> Bool {
        switch (message.state, expected) {
        case (.sending, .sending), (.completed, .completed), (.stopped, .stopped), (.failed, .failed): true
        default: false
        }
    }

    /// Starts a direct image request, preserves pending attachment chips and visibly consumes a valid result.
    @Test func generateImageBuildsImageOperationAndPresentsDecodedPart() throws {
        let settings = settings()
        let (store, engine) = makeStore(settings: settings)
        let chatID = store.newChat()
        let attachment = Attachment(id: UUID(), kind: .text(fileName: "note.txt", text: "pending", truncated: false), reservedBytes: 7)
        store.updateDraft(chatID: chatID) {
            $0.text = "  a blue paper boat  "
            $0.attachments = [attachment]
        }

        #expect(store.generateImage(chatID: chatID, size: nil) == .started)
        let handle = try #require(engine.starts.last)
        #expect(handle.kind == .image)
        #expect(handle.snapshot.operationKind == .image)
        #expect(handle.snapshot.body["size"] == .string("1024x1024"))
        #expect(store.chats[0].draft.text.isEmpty)
        #expect(store.chats[0].draft.attachments.map(\.id) == [attachment.id])
        #expect(store.chats[0].messages.count == 2)
        #expect(store.chats[0].messages.allSatisfy { $0.imagePrompt == "a blue paper boat" })

        engine.finish(handle, outcome: .completedImage(try png(color: NSColor(red: 0, green: 0, blue: 1, alpha: 1))))
        let assistant = try #require(store.chats[0].messages.last)
        #expect(hasState(assistant, .completed))
        #expect(imageParts(assistant).count == 1)
        #expect(imageParts(assistant)[0].mimeType == "image/png")
        #expect(imageParts(assistant)[0].fileExtension == "png")
    }

    /// Routes only a leading case-insensitive `/imagine` directive and excludes both image turns from later chat context.
    @Test func imagineRoutingAndContextExcludeBothImageTurns() throws {
        let (store, engine) = makeStore(settings: settings())
        let chatID = store.newChat()
        store.updateDraft(chatID: chatID) { $0.text = "  /IMAGINE   a glass forest  " }
        #expect(store.send(chatID: chatID) == .started)
        let imageHandle = try #require(engine.starts.last)
        #expect(imageHandle.snapshot.operationKind == .image)
        #expect(imageHandle.snapshot.body["size"] == .string("1024x1024"))
        engine.finish(imageHandle, outcome: .completedImage(try png(color: NSColor(red: 0, green: 1, blue: 0, alpha: 1))))

        store.updateDraft(chatID: chatID) { $0.text = "ordinary /imagine embedded" }
        #expect(store.send(chatID: chatID) == .started)
        let chatHandle = try #require(engine.starts.last)
        #expect(chatHandle.snapshot.operationKind == .chat)
        let messageValues = try #require(chatHandle.snapshot.body["messages"])
        let serializedStrings = strings(in: messageValues)
        #expect(serializedStrings.contains("ordinary /imagine embedded"))
        #expect(!serializedStrings.contains("a glass forest"))
        #expect(store.chats[0].messages.filter { $0.imagePrompt == "a glass forest" }.count == 2)
    }

    /// Rejects empty and invalid-provider generation without consuming the composer draft or appending turns.
    @Test func imageGuardsPreserveDraftAndCreateNoTurns() {
        let noProviderSettings = settings(withImageProvider: false)
        let (unconfiguredStore, _) = makeStore(settings: noProviderSettings)
        let unconfiguredChat = unconfiguredStore.newChat()
        unconfiguredStore.updateDraft(chatID: unconfiguredChat) { $0.text = "keep this prompt" }
        #expect(unconfiguredStore.generateImage(chatID: unconfiguredChat, size: nil).isLocalError)
        #expect(unconfiguredStore.chats[0].messages.isEmpty)
        #expect(unconfiguredStore.chats[0].draft.text == "keep this prompt")

        var invalidSettings = settings()
        invalidSettings.imageProvider?.modelID = ""
        let (invalidStore, _) = makeStore(settings: invalidSettings)
        let invalidChat = invalidStore.newChat()
        invalidStore.updateDraft(chatID: invalidChat) { $0.text = "  /imagine   " }
        #expect(invalidStore.send(chatID: invalidChat) == .empty)
        #expect(invalidStore.chats[0].messages.isEmpty)
        #expect(invalidStore.chats[0].draft.text == "  /imagine   ")
        invalidStore.updateDraft(chatID: invalidChat) { $0.text = "keep invalid prompt" }
        #expect(invalidStore.generateImage(chatID: invalidChat, size: nil).isLocalError)
        #expect(invalidStore.chats[0].messages.isEmpty)
        #expect(invalidStore.chats[0].draft.text == "keep invalid prompt")
    }

    /// Retries a failed image attempt from its exact snapshot and does not duplicate the user prompt turn.
    @Test func retryUsesCapturedImageKindAndSnapshot() throws {
        let (store, engine) = makeStore(settings: settings())
        let chatID = store.newChat()
        store.updateDraft(chatID: chatID) { $0.text = "a copper kite" }
        #expect(store.generateImage(chatID: chatID, size: "768x768") == .started)
        let originalHandle = try #require(engine.starts.last)
        engine.finish(originalHandle, outcome: .failed(ErrorNotice(message: "Synthetic failure.", kind: .transport("synthetic"))))
        #expect(store.retry(chatID: chatID) == .started)

        let retryHandle = try #require(engine.starts.last)
        #expect(retryHandle.kind == .image)
        #expect(retryHandle.snapshot.operationKind == .image)
        #expect(retryHandle.snapshot.operationPath == originalHandle.snapshot.operationPath)
        #expect(retryHandle.snapshot.body == originalHandle.snapshot.body)
        #expect(retryHandle.snapshot.operationKind == originalHandle.snapshot.operationKind)
        #expect(store.chats[0].messages.filter { $0.role == .user }.count == 1)
        engine.finish(retryHandle, outcome: .completedImage(try png(color: NSColor(red: 1, green: 0.5, blue: 0, alpha: 1))))
        #expect(imageParts(try #require(store.chats[0].messages.last)).count == 1)
    }

    /// Replaces the old image exactly once after successful image regeneration.
    @Test func successfulRegenerationReplacesPreviousImage() throws {
        let (store, engine) = makeStore(settings: settings())
        let chatID = store.newChat()
        store.updateDraft(chatID: chatID) { $0.text = "a red lighthouse" }
        #expect(store.generateImage(chatID: chatID, size: nil) == .started)
        let original = try #require(engine.starts.last)
        let oldBytes = try png(color: NSColor(red: 1, green: 0, blue: 0, alpha: 1))
        engine.finish(original, outcome: .completedImage(oldBytes))
        let originalID = try #require(store.chats[0].messages.last?.id)

        #expect(store.regenerate(chatID: chatID) == .started)
        let replacementHandle = try #require(engine.starts.last)
        #expect(replacementHandle.kind == .image)
        #expect(replacementHandle.snapshot.operationKind == .image)
        let newBytes = try png(color: NSColor(red: 0, green: 0, blue: 1, alpha: 1))
        engine.finish(replacementHandle, outcome: .completedImage(newBytes))

        let replacement = try #require(store.chats[0].messages.last)
        #expect(replacement.id != originalID)
        #expect(hasState(replacement, .completed))
        #expect(imageParts(replacement).count == 1)
        #expect(imageParts(replacement)[0].data == newBytes)
        #expect(store.chats[0].messages.filter { $0.role == .assistant }.count == 1)
    }

    /// Failed image regeneration keeps the old image visible and appends the existing sanitized notice.
    @Test func failedRegenerationPreservesPreviousImage() throws {
        let (store, engine) = makeStore(settings: settings())
        let chatID = store.newChat()
        store.updateDraft(chatID: chatID) { $0.text = "a quiet moon" }
        #expect(store.generateImage(chatID: chatID, size: nil) == .started)
        let original = try #require(engine.starts.last)
        let originalBytes = try png(color: NSColor(red: 1, green: 1, blue: 0, alpha: 1))
        engine.finish(original, outcome: .completedImage(originalBytes))

        #expect(store.regenerate(chatID: chatID) == .started)
        let replacementHandle = try #require(engine.starts.last)
        let failure = ErrorNotice(message: "Synthetic failure.", kind: .transport("synthetic"))
        engine.finish(replacementHandle, outcome: .failed(failure))
        let retained = try #require(store.chats[0].messages.last)
        #expect(imageParts(retained).count == 1)
        #expect(imageParts(retained)[0].data == originalBytes)
        #expect(retained.error == failure)
    }

    /// Stop before a terminal image result leaves no image part and marks the placeholder stopped.
    @Test func stoppingImageGenerationProducesNoImagePart() throws {
        let (store, engine) = makeStore(settings: settings())
        let chatID = store.newChat()
        store.updateDraft(chatID: chatID) { $0.text = "an amber mountain" }
        #expect(store.generateImage(chatID: chatID, size: nil) == .started)
        let handle = try #require(engine.starts.last)
        store.stop(chatID: chatID)
        engine.finish(handle, outcome: .completedImage(try png(color: NSColor(red: 1, green: 0, blue: 0, alpha: 1))))
        let assistant = try #require(store.chats[0].messages.last)
        #expect(hasState(assistant, .stopped))
        #expect(imageParts(assistant).isEmpty)
    }

    /// A malformed successful transport result fails presentation without retaining an image part.
    @Test func invalidImageCompletionFailsVisibleMessage() throws {
        let (store, engine) = makeStore(settings: settings())
        let chatID = store.newChat()
        store.updateDraft(chatID: chatID) { $0.text = "a synthetic invalid image" }
        #expect(store.generateImage(chatID: chatID, size: nil) == .started)
        let handle = try #require(engine.starts.last)
        engine.finish(handle, outcome: .completedImage(Data("not image bytes".utf8)))
        let assistant = try #require(store.chats[0].messages.last)
        #expect(hasState(assistant, .failed))
        #expect(imageParts(assistant).isEmpty)
        #expect(assistant.error?.message == "The generated file is not a supported image.")
    }
}

/// MainActor engine double that records immutable handles and replays one terminal outcome.
@MainActor
private final class RecordingImageEngine: OperationEngine {
    private(set) var starts: [OperationHandle] = []
    private weak var observer: (any OperationObserver)?

    /// Records each attempt and retains its observer weakly without executing transport work.
    func start(handle: OperationHandle, observer: any OperationObserver) {
        starts.append(handle)
        self.observer = observer
    }

    /// No transport exists in this test double, so cancellation only invalidates the store's handle.
    func cancel(chatID: UUID) {}

    /// Delivers a captured operation's terminal result through the real store observer seam.
    func finish(_ handle: OperationHandle, outcome: OperationOutcome) {
        observer?.didFinish(handle: handle, outcome: outcome)
    }
}

/// Distinguishes the `.localError` send result without changing its production enum conformances.
private extension SendResult {
    /// Returns whether this result rejected the request locally.
    var isLocalError: Bool {
        if case .localError = self { true } else { false }
    }
}
