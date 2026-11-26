// ImplicitImageFollowupTests.swift — bare image commands reuse the last successful answer through the existing bounded batch flow.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat

/// Covers the reported story/follow-up sequence without networking, files or shared settings.
@MainActor
struct ImplicitImageFollowupTests {
    /// The exact ant-story request followed by “make 3 images” prepares once and generates three distinct-seed images.
    @Test func antLookingForHomeThenMakeThreeImages() throws {
        let engine = ImplicitImageEngine()
        var settings = LocalProviderPresets.settings
        settings.defaultImageProviderID = LocalProviderPresets.imageID
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
        let id = store.newChat()
        let storyRequest = "write a story about an ant looking for home"
        let story = "She crossed the garden beneath a falling leaf, searching for the warm doorway of her lost nest."
        store.updateDraft(chatID: id) { $0.text = storyRequest }
        #expect(store.send(chatID: id) == .started)
        let storyHandle = try #require(engine.starts.last)
        store.didAppend(handle: storyHandle, thought: "PRIVATE_STORY_THOUGHT", answer: story)
        store.didFinish(handle: storyHandle, outcome: .completed(finishReason: "stop"))

        store.updateDraft(chatID: id) { $0.text = "make 3 images" }
        #expect(store.send(chatID: id) == .started)
        let preparation = try #require(engine.starts.last)
        #expect(preparation.kind == .chat)
        let body = String(decoding: try RequestBuilder().encode(preparation.snapshot.body), as: UTF8.self)
        #expect(body.contains(storyRequest))
        #expect(body.contains(story))
        #expect(!body.contains("PRIVATE_STORY_THOUGHT"))
        let prompt = "A tiny ant searching beneath a fallen leaf for the doorway of her nest, garden illustration."
        try finishImageToolPlan(Array(repeating: prompt, count: 3), handle: preparation, store: store)

        let bytes = try png()
        var seeds = Set<Double>()
        for _ in 0..<3 {
            let image = try #require(engine.starts.last)
            #expect(image.kind == .image)
            #expect(image.snapshot.body["prompt"] == .string(prompt))
            guard case .number(let seed) = image.snapshot.body["seed"] else {
                Issue.record("Native image batch requires a seed")
                return
            }
            #expect(seeds.insert(seed).inserted)
            store.didFinish(handle: image, outcome: .completedImage(bytes))
        }
        #expect(engine.starts.filter { $0.kind == .chat }.count == 2)
        #expect(engine.starts.filter { $0.kind == .image }.count == 3)
        #expect(store.activeOperations.isEmpty)
        #expect(store.chats[0].messages.flatMap(\.parts).filter {
            if case .image = $0 { return true }; return false
        }.count == 3)
    }

    /// Missing context is clarified by the LLM; no image is admitted without an explicit validated tool call.
    @Test func bareCommandsCanClarifyMissingContext() throws {
        let engine = ImplicitImageEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { LocalProviderPresets.settings }, engine: engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "make 3 images" }
        #expect(store.send(chatID: id) == .started)
        let request = try #require(engine.starts.last)
        #expect(request.kind == .chat)
        #expect(request.snapshot.body["tools"] != nil)
        store.didAppend(handle: request, thought: nil, answer: "What should the images show?")
        store.didFinish(handle: request, outcome: .completed(finishReason: "stop"))
        #expect(engine.starts.count == 1)
        #expect(store.activeOperations.isEmpty)
        #expect(store.chats[0].messages.last?.answerText == "What should the images show?")
    }

    /// Quoted, negated and text-writing requests remain ordinary chat, and explicit subjects are not consumed by follow-up grammar.
    @Test func ordinaryTextAndExplicitSubjectsAreNotBareFollowups() throws {
        let engine = ImplicitImageEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { LocalProviderPresets.settings }, engine: engine)
        let id = store.newChat()
        for command in ["\"make 3 images\"", "Do not make 3 images", "How do I make 3 images?",
                        "make an image prompt for an ant", "make an image description for an ant"] {
            #expect(try ConversationalImageIntent.contextualRequest(command) == nil)
            store.updateDraft(chatID: id) { $0.text = command }
            #expect(store.send(chatID: id) == .started)
            #expect(engine.starts.last?.kind == .chat)
            let active = try #require(engine.starts.last)
            store.stop(chatID: id)
            store.didFinish(handle: active, outcome: .stopped)
        }
        #expect(try ConversationalImageIntent.contextualRequest("make an image of an ant") == nil)
        #expect(ConversationalImageIntent.parse("make an image of an ant") == .prompt("an ant"))
        #expect(try ConversationalImageIntent.contextualRequest("make 3 images of a new subject")?.source == .subject("a new subject"))
        #expect(try ConversationalImageIntent.contextualRequest("make 3 images based on the storybook") == nil)
    }

    /// Builds a tiny valid in-memory image for the real store's decoded-image terminal transition.
    private func png() throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        for y in 0..<2 { for x in 0..<2 { bitmap.setColor(.blue, atX: x, y: y) } }
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }
}

/// Records captured requests while tests explicitly control completion and cancellation.
@MainActor private final class ImplicitImageEngine: OperationEngine {
    private(set) var starts: [OperationHandle] = []
    /// Admits no network work; stores only the bounded snapshot supplied by the production store.
    func start(handle: OperationHandle, observer: any OperationObserver) { starts.append(handle) }
    /// No asynchronous work remains in this deterministic fixture.
    func cancel(chatID: UUID) {}
}
