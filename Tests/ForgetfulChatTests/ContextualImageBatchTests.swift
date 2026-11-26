// ContextualImageBatchTests.swift — explicit story/chat preparation, bounded serial image batches and cancellation.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat

/// Verifies real request snapshots and RAM-only batch transitions with synthetic completion callbacks.
@MainActor
struct ContextualImageBatchTests {
    /// New sessions use exclusive defaults; valid prior selections still win, and deleting all chats restores defaults.
    @Test func newChatsUseDefaultsWhenPreviousChoicesAreUnavailable() throws {
        var settings = LocalProviderPresets.settings
        var chat = LocalProviderPresets.chat
        chat.id = UUID()
        chat.name = "Other chat"
        var image = LocalProviderPresets.image
        image.id = UUID()
        settings.providers.insert(chat, at: 0)
        settings.additionalImageProviders = [image]
        settings.defaultChatProviderID = chat.id
        settings.defaultImageProviderID = image.id
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: ContextBatchEngine())
        let first = store.newChat()
        #expect(store.chats[0].providerID == chat.id)
        #expect(store.chats[0].imageProviderID == image.id)
        settings.defaultChatProviderID = LocalProviderPresets.chatID
        settings.defaultImageProviderID = LocalProviderPresets.imageID
        let second = store.newChat()
        #expect(store.chats[1].providerID == chat.id)
        #expect(store.chats[1].imageProviderID == image.id)
        store.deleteChat(chatID: first)
        store.deleteChat(chatID: second)
        _ = store.newChat()
        #expect(store.chats[0].providerID == LocalProviderPresets.chatID)
        #expect(store.chats[0].imageProviderID == LocalProviderPresets.imageID)
    }

    /// Story requests prepare exactly one text prompt then reuse it in three distinct-seed serial requests.
    @Test func butterflyStoryProducesThreeImagesFromOnePreparedPrompt() throws {
        var settings = LocalProviderPresets.settings
        settings.defaultImageProviderID = LocalProviderPresets.imageID
        settings.imagePromptInstructions = "Return one image prompt from the supplied story."
        let engine = ContextBatchEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "write a story about a butterfly" }
        #expect(store.send(chatID: id) == .started)
        let storyHandle = try #require(engine.starts.last)
        let story = "A blue butterfly rescued a lost firefly in a moonlit garden."
        store.didAppend(handle: storyHandle, thought: "PRIVATE_STORY_THOUGHT", answer: story)
        store.didFinish(handle: storyHandle, outcome: .completed(finishReason: "stop"))
        store.updateDraft(chatID: id) { $0.text = "generate 3 pictures based on the story" }
        #expect(store.send(chatID: id) == .started)
        let preparation = try #require(engine.starts.last)
        #expect(preparation.kind == .chat)
        let body = String(decoding: try RequestBuilder().encode(preparation.snapshot.body), as: UTF8.self)
        #expect(body.contains(story))
        #expect(body.contains("write a story about a butterfly"))
        #expect(body.contains(settings.imagePromptInstructions))
        #expect(!body.contains("PRIVATE_STORY_THOUGHT"))
        let prompt = "A blue butterfly and glowing firefly above a moonlit garden, storybook illustration."
        try finishImageToolPlan(Array(repeating: prompt, count: 3), handle: preparation, store: store)
        store.updateDraft(chatID: id) { $0.text = "new unsent draft" }
        var seeds: Set<Double> = []
        for index in 0..<3 {
            let image = try #require(engine.starts.last)
            #expect(image.kind == .image)
            #expect(image.snapshot.body["prompt"] == .string(prompt))
            guard case .number(let seed) = image.snapshot.body["seed"] else {
                Issue.record("Native SD batch requires explicit distinct seeds")
                return
            }
            #expect(seeds.insert(seed).inserted)
            #expect(store.activeOperations.count == 1)
            store.didFinish(handle: image, outcome: .completedImage(try png()))
            store.didFinish(handle: image, outcome: .completedImage(try png())) // Late duplicate cannot admit another image.
            #expect(engine.starts.count == 3 + min(index + 1, 2))
        }
        #expect(engine.starts.filter { $0.kind == .chat }.count == 2)
        #expect(engine.starts.filter { $0.kind == .image }.count == 3)
        #expect(store.activeOperations.isEmpty)
        #expect(store.chats[0].messages.filter { $0.role == .user && $0.generatedImagePrompt != nil }.count == 1)
        #expect(imageCount(store) == 3)
        #expect(store.chats[0].draft.text == "new unsent draft")
    }

    /// Whole-chat requests use eligible prior text and prepare one prompt for both singular and plural forms.
    @Test func chatRequestsAnalyzeConversationBeforeGenerating() throws {
        for command in ["generate an image based on the chat", "generate 2 images based on the chat"] {
            let engine = ContextBatchEngine()
            var settings = LocalProviderPresets.settings
            settings.defaultImageProviderID = LocalProviderPresets.imageID
            let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
            let id = store.newChat()
            store.updateDraft(chatID: id) { $0.text = "Let's discuss a red butterfly" }
            #expect(store.send(chatID: id) == .started)
            let old = try #require(engine.starts.last)
            store.didAppend(handle: old, thought: "PRIVATE_CONTEXT_THOUGHT", answer: "The red butterfly lives beside a blue river.")
            store.didFinish(handle: old, outcome: .completed(finishReason: "stop"))
            store.updateDraft(chatID: id) {
                $0.text = command
                $0.attachments = [Attachment(id: UUID(), kind: .text(fileName: "private.txt", text: "PRIVATE_ATTACHMENT", truncated: false), reservedBytes: 18)]
            }
            #expect(store.send(chatID: id) == .started)
            let handle = try #require(engine.starts.last)
            #expect(handle.kind == .chat)
            let body = String(decoding: try RequestBuilder().encode(handle.snapshot.body), as: UTF8.self)
            #expect(body.contains("red butterfly"))
            #expect(body.contains("blue river"))
            #expect(!body.contains("PRIVATE_CONTEXT_THOUGHT"))
            #expect(body.contains("PRIVATE_ATTACHMENT"))
            #expect(store.chats[0].draft.attachments.isEmpty)
            #expect(store.chats[0].messages.last(where: { $0.role == .user })?.attachments.count == 1)
            try finishImageToolPlan(Array(repeating: "Red butterfly above a blue river.", count: command.contains("2") ? 2 : 1), handle: handle, store: store)
            #expect(engine.starts.last?.kind == .image)
            store.stop(chatID: id)
        }
    }

    /// Stop and transport failure retain completed images while discarding remaining explicit batch admissions.
    @Test func stoppingOrFailingSecondImageDropsRemainder() throws {
        for stop in [true, false] {
            let engine = ContextBatchEngine()
            var settings = LocalProviderPresets.settings
            settings.defaultImageProviderID = LocalProviderPresets.imageID
            let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
            let id = store.newChat()
            store.updateDraft(chatID: id) { $0.text = "A butterfly in a garden" }
            #expect(store.send(chatID: id) == .started)
            let first = try #require(engine.starts.last)
            store.didAppend(handle: first, thought: nil, answer: "A butterfly in a garden")
            store.didFinish(handle: first, outcome: .completed(finishReason: "stop"))
            store.updateDraft(chatID: id) { $0.text = "generate 3 pictures based on the story" }
            #expect(store.send(chatID: id) == .started)
            let prep = try #require(engine.starts.last)
            try finishImageToolPlan(Array(repeating: "Butterfly in a garden, illustration.", count: 3), handle: prep, store: store)
            let image1 = try #require(engine.starts.last)
            store.didFinish(handle: image1, outcome: .completedImage(try png()))
            let image2 = try #require(engine.starts.last)
            if stop { store.stop(chatID: id) }
            else { store.didFinish(handle: image2, outcome: .failed(.init(message: "Synthetic failure", kind: .transport("synthetic")))) }
            store.didFinish(handle: image2, outcome: .completedImage(try png()))
            #expect(engine.starts.filter { $0.kind == .image }.count == 2)
            #expect(imageCount(store) == 1)
            #expect(store.activeOperations.isEmpty)
        }
    }

    /// Empty context can produce clarification; invalid tool counts never admit image generation.
    @Test func invalidToolCountsNeverStartImages() throws {
        for count in [0, 100] {
            let engine = ContextBatchEngine()
            var settings = LocalProviderPresets.settings
            settings.defaultImageProviderID = LocalProviderPresets.imageID
            let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
            let id = store.newChat()
            store.updateDraft(chatID: id) { $0.text = "generate pictures based on the story" }
            #expect(store.send(chatID: id) == .started)
            let handle = try #require(engine.starts.last)
            let invalidPrompts = Array(repeating: "Synthetic butterfly", count: count)
            try finishImageToolPlan(invalidPrompts, handle: handle, store: store)
            let repair = try #require(engine.starts.last)
            #expect(repair.opToken != handle.opToken)
            try finishImageToolPlan(invalidPrompts, handle: repair, store: store)
            #expect(engine.starts.count == 2)
            #expect(engine.starts.allSatisfy { $0.kind == .chat })
            #expect(store.chats[0].messages.flatMap(\.parts).contains { if case .error = $0 { return true }; return false })
        }
    }

    /// Builds one valid tiny fixture in RAM, avoiding any Save action or shared clipboard.
    private func png() throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        for y in 0..<2 { for x in 0..<2 { bitmap.setColor(.blue, atX: x, y: y) } }
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }

    /// Counts visible successful image parts after serial completion or cancellation.
    private func imageCount(_ store: ChatsStore) -> Int {
        store.chats.flatMap(\.messages).flatMap(\.parts).filter { if case .image = $0 { return true }; return false }.count
    }
}

/// Records serial admissions while the test controls callback timing and stale deliveries.
@MainActor private final class ContextBatchEngine: OperationEngine {
    var starts: [OperationHandle] = []
    /// Captures the immutable snapshot without starting network work.
    func start(handle: OperationHandle, observer: any OperationObserver) { starts.append(handle) }
    /// Has no background task to cancel.
    func cancel(chatID: UUID) {}
}

/// Delivers a complete native image action while leaving provider execution under each store test's control.
@MainActor
func finishImageToolPlan(_ prompts: [String], handle: OperationHandle, store: ChatsStore) throws {
    let arguments = String(decoding: try JSONSerialization.data(withJSONObject: ["mode": Set(prompts).count > 1 ? "different_scenes" : "same_scene", "images": prompts.map { ["prompt": $0] }]), as: UTF8.self)
    store.didReceiveImageToolCall(handle: handle, arguments: arguments)
    store.didFinish(handle: handle, outcome: .completed(finishReason: "tool_calls"))
}
