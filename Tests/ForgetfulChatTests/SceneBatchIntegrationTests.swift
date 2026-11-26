// SceneBatchIntegrationTests.swift — real request/store transitions for direct subjects, varied story scenes and 99-image batches.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat

/// Checks complete prompt plans and captured image submissions without contacting external services.
@MainActor
struct SceneBatchIntegrationTests {
    /// Direct counted subjects prepare once and can complete a full 99-image batch with distinct seeds.
    @Test func directSubjectAndNinetyNineImageLimit() throws {
        let engine = SceneIntegrationEngine()
        var settings = LocalProviderPresets.settings
        settings.defaultImageProviderID = LocalProviderPresets.imageID
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "generate 99 pictures of a dog walking in the forest" }
        #expect(store.send(chatID: id) == .started)
        let preparation = try #require(engine.starts.last)
        #expect(preparation.kind == .chat)
        let text = String(decoding: try RequestBuilder().encode(preparation.snapshot.body), as: UTF8.self)
        #expect(text.contains("dog walking in the forest"))
        #expect(store.chats[0].messages.first?.operationKind == .chat)
        try finishImageToolPlan(Array(repeating: "A dog walking through a green forest.", count: 99), handle: preparation, store: store)
        let image = try png()
        var seeds: Set<Double> = []
        for _ in 0..<99 {
            let handle = try #require(engine.starts.last)
            #expect(handle.kind == .image)
            #expect(handle.snapshot.body["prompt"] == .string("A dog walking through a green forest."))
            guard case .number(let seed) = handle.snapshot.body["seed"] else { Issue.record("Missing SD seed"); return }
            #expect(seeds.insert(seed).inserted)
            store.didFinish(handle: handle, outcome: .completedImage(image))
        }
        #expect(engine.starts.count == 100)
        #expect(store.activeOperations.isEmpty)
    }

    /// Story-linked different scenes use the visible different-scene instruction and dispatch different prompts in order.
    @Test func butterflyForestAndFieldUseTwoPrompts() throws {
        var settings = LocalProviderPresets.settings
        settings.defaultImageProviderID = LocalProviderPresets.imageID
        settings.imageVariationInstructions = "VISIBLE_DIFFERENT_SCENE_INSTRUCTION"
        let engine = SceneIntegrationEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "write a story about a butterfly" }
        #expect(store.send(chatID: id) == .started)
        let story = try #require(engine.starts.last)
        store.didAppend(handle: story, thought: "PRIVATE_THOUGHT", answer: "She crossed the meadow and found her home among the trees.")
        store.didFinish(handle: story, outcome: .completed(finishReason: "stop"))
        store.updateDraft(chatID: id) { $0.text = "generate 2 pictures of the butterfly in the forest and in the field from the story" }
        #expect(store.send(chatID: id) == .started)
        let plan = try #require(engine.starts.last)
        let body = String(decoding: try RequestBuilder().encode(plan.snapshot.body), as: UTF8.self)
        #expect(body.contains(settings.imageVariationInstructions))
        #expect(body.contains("butterfly") && body.contains("forest") && body.contains("field"))
        #expect(!body.contains("PRIVATE_THOUGHT"))
        let prompts = ["The butterfly in a shadowy forest.", "The butterfly above a sunny field."]
        try finishImageToolPlan(prompts, handle: plan, store: store)
        let first = try #require(engine.starts.last)
        #expect(first.snapshot.body["prompt"] == .string(prompts[0]))
        store.didFinish(handle: first, outcome: .completedImage(try png()))
        let second = try #require(engine.starts.last)
        #expect(second.snapshot.body["prompt"] == .string(prompts[1]))
        #expect(second.snapshot.body["seed"] != first.snapshot.body["seed"])
        store.didFinish(handle: second, outcome: .completedImage(try png()))
        #expect(store.chats[0].messages.filter { $0.role == .user && $0.generatedImagePrompt != nil }.map(\.generatedImagePrompt) == prompts.map(Optional.some))
        store.updateDraft(chatID: id) { $0.text = "generate an image based on the story" }
        #expect(store.send(chatID: id) == .started)
        let repeated = try #require(engine.starts.last)
        let repeatedBody = String(decoding: try RequestBuilder().encode(repeated.snapshot.body), as: UTF8.self)
        #expect(repeatedBody.contains("She crossed the meadow"))
        #expect(!repeatedBody.contains("shadowy forest"))

    }

    /// Creates only a tiny valid image in RAM for terminal state transitions.
    private func png() throws -> Data {
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        for y in 0..<2 { for x in 0..<2 { rep.setColor(.blue, atX: x, y: y) } }
        return try #require(rep.representation(using: .png, properties: [:]))
    }
}

/// Captures immutable admissions while the tests control all terminal events.
@MainActor private final class SceneIntegrationEngine: OperationEngine {
    var starts: [OperationHandle] = []
    /// Records the next bounded request without network access.
    func start(handle: OperationHandle, observer: any OperationObserver) { starts.append(handle) }
    /// Has no asynchronous provider work.
    func cancel(chatID: UUID) {}
}
