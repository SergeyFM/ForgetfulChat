// ConversationalImageUATTests.swift — synthetic acceptance for description-to-image
// conversation routing, scoped context disclosure and immutable image replay.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat

/// Exercises real request construction and RAM transcript transitions without provider networking.
@MainActor
struct ConversationalImageUATTests {
    /// Builds isolated chat/image profiles with explicit capabilities and no credentials.
    private func settings(imageEnabled: Bool = true) -> AppSettings {
        var settings = AppSettings.initial
        var provider = ProviderConfig(name: "Synthetic chat", baseURL: "http://127.0.0.1:8000/v1")
        provider.models = [ModelEntry(id: "chat-model", chat: .supported)]
        provider.selectedModelID = "chat-model"
        settings.providers = [provider]
        if imageEnabled {
            var image = ImageProviderConfig(name: "Synthetic image")
            image.modelID = "image-model"
            settings.imageProvider = image
        }
        return settings
    }

    /// Creates the production store/request builder with a manually driven operation engine.
    private func store(_ settings: AppSettings) -> (ChatsStore, ConversationalImageEngine) {
        let engine = ConversationalImageEngine()
        return (ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine), engine)
    }

    /// Completes a synthetic answer while retaining a distinct private thought for disclosure checks.
    private func describe(_ text: String, in store: ChatsStore, engine: ConversationalImageEngine, chatID: UUID) throws {
        store.updateDraft(chatID: chatID) { $0.text = "make a good picture description for a butterfly in the tree." }
        #expect(store.send(chatID: chatID) == .started)
        let handle = try #require(engine.starts.last)
        #expect(handle.kind == .chat)
        store.didAppend(handle: handle, thought: "synthetic private thought", answer: text)
        store.didFinish(handle: handle, outcome: .completed(finishReason: "stop"))
    }

    /// Proves the requested two-step workflow generates from the answer and presents a real decoded image part.
    @Test func butterflyDescriptionThenNaturalImageRequest() throws {
        let (store, engine) = store(settings())
        let chatID = store.newChat()
        let description = "A blue butterfly rests on a sunlit tree branch, wings luminous against green leaves."
        try describe(description, in: store, engine: engine, chatID: chatID)
        let request = "now generate a picture from this description"
        let attachment = Attachment(id: UUID(), kind: .text(fileName: "pending.txt", text: "private attachment", truncated: false), reservedBytes: 18)
        store.updateDraft(chatID: chatID) { $0.text = request; $0.attachments = [attachment] }
        #expect(store.send(chatID: chatID) == .started)
        let preparation = try #require(engine.starts.last)
        #expect(preparation.kind == .chat)
        let preparationBody = String(decoding: try RequestBuilder().encode(preparation.snapshot.body), as: UTF8.self)
        #expect(preparationBody.contains(description))
        #expect(!preparationBody.contains("synthetic private thought"))
        #expect(preparationBody.contains("private attachment"))
        try finishImageToolPlan([description], handle: preparation, store: store)
        let imageHandle = try #require(engine.starts.last)
        #expect(engine.starts.count == 3)
        #expect(imageHandle.kind == .image)
        #expect(imageHandle.snapshot.body["prompt"] == .string(description))
        #expect(imageHandle.snapshot.body["messages"] == nil)
        #expect(store.chats[0].messages[2].answerText == request)
        #expect(store.chats[0].messages.contains { $0.generatedImagePrompt == description && $0.role == .user })
        #expect(store.chats[0].draft.attachments.isEmpty)

        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        for y in 0..<2 { for x in 0..<2 { bitmap.setColor(.blue, atX: x, y: y) } }
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        store.didFinish(handle: imageHandle, outcome: .completedImage(png))
        let message = try #require(store.chats[0].messages.last)
        let images = message.parts.compactMap { if case .image(let image) = $0 { image } else { nil } }
        #expect(images.count == 1)
        #expect(images.first?.data == png)
        #expect(images.first?.mimeType == "image/png")
    }

    /// Missing references reach only the current chat; missing image configuration exposes no generation tool.
    @Test func missingReferencesStayChatScopedAndMissingProviderExposesNoTool() throws {
        let (store, engine) = store(settings())
        let first = store.newChat()
        try describe("Another chat description", in: store, engine: engine, chatID: first)
        let second = store.newChat()
        store.updateDraft(chatID: second) { $0.text = "generate a picture from this description" }
        #expect(store.send(chatID: second) == .started)
        let clarification = try #require(engine.starts.last)
        let body = String(decoding: try RequestBuilder().encode(clarification.snapshot.body), as: UTF8.self)
        #expect(!body.contains("Another chat description"))
        store.didAppend(handle: clarification, thought: nil, answer: "Which description should I use?")
        store.didFinish(handle: clarification, outcome: .completed(finishReason: "stop"))
        #expect(engine.starts.count == 2)
        #expect(store.chats[1].messages.last?.answerText == "Which description should I use?")

        let (unconfigured, missingEngine) = self.store(settings(imageEnabled: false))
        let id = unconfigured.newChat()
        unconfigured.updateDraft(chatID: id) { $0.text = "generate a picture of a butterfly" }
        #expect(unconfigured.send(chatID: id) == .started)
        let request = try #require(missingEngine.starts.last)
        #expect(request.kind == .chat)
        #expect(request.snapshot.body["tools"] == nil)
        #expect(missingEngine.starts.count == 1)
    }

    /// Keeps text-generation requests, quoted commands, ordinary discussion and embedded image terms on chat.
    @Test func descriptionAndDiscussionAreNotImageCommands() {
        for text in ["make a good picture description for a butterfly in the tree.",
                     "generate an image description for a butterfly", "generate an image prompt for a tree",
                     "write a picture description", "How do I generate a picture?", "Do not generate a picture of a tree",
                     "The user said generate a picture of a tree", "\"generate a picture of a tree\""] {
            #expect(ConversationalImageIntent.parse(text) == nil)
        }
        #expect(ConversationalImageIntent.parse("Please create an image of a butterfly") == .prompt("a butterfly"))
        #expect(ConversationalImageIntent.parse("Can you now generate a picture from this description?") == .previousDescription(additionalInstructions: ""))
        #expect(ConversationalImageIntent.parse("Draw a picture from that description, in watercolor") == .previousDescription(additionalInstructions: "in watercolor"))
    }

    /// Failed/partial/thought-only answers are excluded from the LLM's image-planning context.
    @Test func partialAndThoughtOnlyAnswersCannotSupplyDescription() throws {
        let (store, engine) = store(settings())
        let chatID = store.newChat()
        store.updateDraft(chatID: chatID) { $0.text = "write a description" }
        #expect(store.send(chatID: chatID) == .started)
        let handle = try #require(engine.starts.last)
        store.didAppend(handle: handle, thought: "not a description", answer: "incomplete answer")
        store.didFinish(handle: handle, outcome: .stopped)
        store.updateDraft(chatID: chatID) { $0.text = "generate a picture from this description" }
        #expect(store.send(chatID: chatID) == .started)
        let preparation = try #require(engine.starts.last)
        let body = String(decoding: try RequestBuilder().encode(preparation.snapshot.body), as: UTF8.self)
        #expect(!body.contains("incomplete answer"))
        #expect(!body.contains("not a description"))
        #expect(engine.starts.allSatisfy { $0.kind == .chat })
    }

    /// Replays the exact captured description after a failed image attempt and excludes image turns from later chat context.
    @Test func retryKeepsDescriptionAndImageTurnsStayOutOfChatContext() throws {
        let (store, engine) = store(settings())
        let chatID = store.newChat()
        let description = "A butterfly on a golden branch."
        try describe(description, in: store, engine: engine, chatID: chatID)
        store.updateDraft(chatID: chatID) { $0.text = "now generate a picture from this description" }
        #expect(store.send(chatID: chatID) == .started)
        let preparation = try #require(engine.starts.last)
        try finishImageToolPlan([description], handle: preparation, store: store)
        let original = try #require(engine.starts.last)
        #expect(original.kind == .image)
        store.didFinish(handle: original, outcome: .failed(ErrorNotice(message: "Synthetic failure", kind: .transport("synthetic"))))
        #expect(store.retry(chatID: chatID) == .started)
        let retry = try #require(engine.starts.last)
        #expect(retry.snapshot.body == original.snapshot.body)
        #expect(retry.snapshot.body["prompt"] == .string(description))
        store.didFinish(handle: retry, outcome: .stopped)
        store.updateDraft(chatID: chatID) { $0.text = "Thanks for the description." }
        #expect(store.send(chatID: chatID) == .started)
        let chat = try #require(engine.starts.last)
        let body = String(data: try RequestBuilder().encode(chat.snapshot.body), encoding: .utf8) ?? ""
        #expect(body.contains(description))
        #expect(!body.contains("now generate a picture"))
        #expect(!body.contains("synthetic private thought"))
    }
}

/// Captures admitted operations while leaving callbacks under each test's control.
@MainActor
private final class ConversationalImageEngine: OperationEngine {
    private(set) var starts: [OperationHandle] = []

    /// Records an immutable request without starting a network operation.
    func start(handle: OperationHandle, observer: any OperationObserver) { starts.append(handle) }

    /// Provides the cancellation seam without background work or retained observers.
    func cancel(chatID: UUID) {}
}
