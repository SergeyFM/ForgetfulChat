// UniversalImageActionTests.swift — plan validation, structured fallback and store execution without phrase-specific routing.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat

/// Checks the shared semantic execution contract with deterministic provider completions.
@MainActor
struct UniversalImageActionTests {
    /// User-language guidance reaches the production planning request and non-English image prompts pass through unchanged.
    @Test func userLanguagePlanningDoesNotForceEnglish() throws {
        let engine = UniversalActionEngine()
        let store = makeStore(engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Нарисуй рыжего кота в саду" }
        #expect(store.send(chatID: id) == .started)
        let request = try #require(engine.starts.last)
        let payload = String(decoding: try RequestBuilder().encode(request.snapshot.body), as: UTF8.self)
        #expect(payload.contains(AppSettings.defaultLanguageInstructions))
        #expect(!payload.contains("concise English prompts"))
        #expect(!payload.contains("complete English image-generation prompts"))
        store.didReceiveImageToolCall(handle: request, arguments: #"{"mode":"same_scene","images":[{"prompt":"Рыжий кот в саду"}]}"#)
        store.didFinish(handle: request, outcome: .completed(finishReason: "tool_calls"))
        #expect(engine.starts.last?.kind == .image)
        #expect(engine.starts.last?.snapshot.body["prompt"] == .string("Рыжий кот в саду"))
    }

    /// Exact reported wording uses the ordinary tool-enabled request and preserves the completed story as context.
    @Test func reportedStoryRequestUsesToolsAndContext() throws {
        let engine = UniversalActionEngine()
        let store = makeStore(engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Write a story about an ant looking for home" }
        #expect(store.send(chatID: id) == .started)
        let story = try #require(engine.starts.last)
        store.didAppend(handle: story, thought: "PRIVATE_THOUGHT", answer: "A red ant found a home in a hollow acorn.")
        store.didFinish(handle: story, outcome: .completed(finishReason: "stop"))
        store.updateDraft(chatID: id) { $0.text = "generate a picture based on the story" }
        #expect(store.send(chatID: id) == .started)
        let request = try #require(engine.starts.last)
        let body = String(decoding: try RequestBuilder().encode(request.snapshot.body), as: UTF8.self)
        #expect(request.snapshot.body["tools"] == .array([ImageActionPlan.tool]))
        #expect(body.contains("red ant") && body.contains("looking for home"))
        #expect(!body.contains("PRIVATE_THOUGHT"))
        store.didReceiveImageToolCall(handle: request, arguments: "{\"mode\":\"same_scene\",\"images\":[{\"prompt\":\"A red ant at a hollow acorn home\"}]}")
        #expect(engine.starts.count == 2)
        store.didFinish(handle: request, outcome: .completed(finishReason: "tool_calls"))
        #expect(engine.starts.last?.kind == .image)
        #expect(engine.starts.last?.snapshot.body["prompt"] == .string("A red ant at a hollow acorn home"))
    }

    /// Structured text is buffered until completion and shown without the JSON envelope; no image request occurs.
    @Test func structuredReplyAndClarificationStayTextOnly() throws {
        let engine = UniversalActionEngine()
        let store = makeStore(engine, mode: .structured)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Generate this" }
        #expect(store.send(chatID: id) == .started)
        let handle = try #require(engine.starts.last)
        #expect(handle.snapshot.body["tools"] == nil)
        store.didAppend(handle: handle, thought: nil, answer: "{\"action\":\"reply\",\"reply\":\"Which subject should I illustrate?\"}")
        #expect(store.chats[0].messages.last?.answerText == "")
        store.didFinish(handle: handle, outcome: .completed(finishReason: "stop"))
        #expect(store.chats[0].messages.last?.answerText == "Which subject should I illustrate?")
        #expect(engine.starts.count == 1)
    }

    /// Structured providers execute the same ordered image plan after complete validation.
    @Test func structuredImageDecisionStartsCapturedDestination() throws {
        let engine = UniversalActionEngine()
        let store = makeStore(engine, mode: .structured)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Illustrate the forest and field" }
        #expect(store.send(chatID: id) == .started)
        let handle = try #require(engine.starts.last)
        store.didAppend(handle: handle, thought: nil, answer: "{\"action\":\"generate_images\",\"mode\":\"different_scenes\",\"images\":[{\"prompt\":\"Butterfly in forest\"},{\"prompt\":\"Butterfly in field\"}]}")
        store.didFinish(handle: handle, outcome: .completed(finishReason: "stop"))
        #expect(engine.starts.last?.kind == .image)
        #expect(engine.starts.last?.snapshot.body["prompt"] == .string("Butterfly in forest"))
        #expect(engine.starts.last?.snapshot.providerID == LocalProviderPresets.zImageID)
    }

    /// A malformed decision permits exactly one LLM schema repair and never admits an image from either invalid response.
    @Test func invalidDecisionRepairsOnceThenFailsClearly() throws {
        let engine = UniversalActionEngine()
        let store = makeStore(engine, mode: .structured)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Generate two images" }
        #expect(store.send(chatID: id) == .started)
        for _ in 0..<2 {
            let handle = try #require(engine.starts.last)
            store.didAppend(handle: handle, thought: nil, answer: "{\"action\":\"generate_images\",\"images\":[]}")
            store.didFinish(handle: handle, outcome: .completed(finishReason: "stop"))
        }
        #expect(engine.starts.count == 2)
        #expect(engine.starts.allSatisfy { $0.kind == .chat })
        #expect(store.activeOperations.isEmpty)
        #expect(store.chats[0].messages.last?.parts.contains { if case .error = $0 { return true }; return false } == true)
    }

    /// Stop after complete arguments but before terminal acknowledgement cannot dispatch an image.
    @Test func stopInvalidatesReceivedToolArguments() throws {
        let engine = UniversalActionEngine()
        let store = makeStore(engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Draw it" }
        #expect(store.send(chatID: id) == .started)
        let handle = try #require(engine.starts.last)
        store.didReceiveImageToolCall(handle: handle, arguments: "{\"mode\":\"same_scene\",\"images\":[{\"prompt\":\"A flower\"}]}")
        store.stop(chatID: id)
        store.didFinish(handle: handle, outcome: .completed(finishReason: "tool_calls"))
        #expect(engine.starts.count == 1)
        #expect(store.activeOperations.isEmpty)
    }

    /// Text-only mode does not advertise image actions even when the user writes an image command.
    @Test func disabledModeStaysOrdinaryChat() throws {
        let engine = UniversalActionEngine()
        let store = makeStore(engine, mode: .disabled)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Generate a picture of a dog" }
        #expect(store.send(chatID: id) == .started)
        #expect(engine.starts.last?.kind == .chat)
        #expect(engine.starts.last?.snapshot.body["tools"] == nil)
    }

    /// Plans enforce the count, envelope and per-prompt bounds without rejecting legitimate identical scene variations.
    @Test func exactPlanBoundariesAndRepeatedScene() throws {
        let prompt = ["prompt": "Same scene"]
        let valid = String(decoding: try JSONSerialization.data(withJSONObject: ["mode": "same_scene", "images": Array(repeating: prompt, count: 99)]), as: UTF8.self)
        #expect(try ImageActionPlan.parse(valid, nativeTool: true) == .images(Array(repeating: "Same scene", count: 99), reply: ""))
        for object: [String: Any] in [["images": []], ["images": Array(repeating: prompt, count: 100)],
                                    ["images": [["prompt": " "]]], ["images": [prompt], "unknown": true],
                                    ["images": [["prompt": String(repeating: "x", count: 65537)]]]] {
            let text = String(decoding: try JSONSerialization.data(withJSONObject: object.merging(["mode": "same_scene"]) { old, _ in old }), as: UTF8.self)
            #expect(throws: ImageActionPlanError.self) { try ImageActionPlan.parse(text, nativeTool: true) }
        }
        #expect(throws: ImageActionPlanError.self) { try ImageActionPlan.parse("Example: " + valid, nativeTool: true) }
    }

    /// Declared scene mode is enforced rather than trusting prose-only prompt instructions.
    @Test func sceneModeRejectsConflictingPromptLists() throws {
        let same = "{\"mode\":\"same_scene\",\"images\":[{\"prompt\":\"Forest\"},{\"prompt\":\"Field\"}]}"
        let different = "{\"mode\":\"different_scenes\",\"images\":[{\"prompt\":\"Forest\"},{\"prompt\":\"Forest\"}]}"
        #expect(throws: ImageActionPlanError.self) { try ImageActionPlan.parse(same, nativeTool: true) }
        #expect(throws: ImageActionPlanError.self) { try ImageActionPlan.parse(different, nativeTool: true) }
        #expect(try ImageActionPlan.parse(same.replacingOccurrences(of: "same_scene", with: "different_scenes"), nativeTool: true) == .images(["Forest", "Field"], reply: ""))
        #expect(throws: ImageActionPlanError.self) { try ImageActionPlan.parse("{\"images\":[{\"prompt\":\"Forest\"}]}", nativeTool: true) }
    }

    /// Uses the image profile default when omitted and forwards a valid requested size for a conversational action.
    @Test func chatImageActionUsesDefaultOrRequestedResolution() throws {
        let defaultEngine = UniversalActionEngine()
        let defaultStore = makeStore(defaultEngine)
        let defaultChat = defaultStore.newChat()
        defaultStore.updateDraft(chatID: defaultChat) { $0.text = "Generate a picture of a mountain" }
        #expect(defaultStore.send(chatID: defaultChat) == .started)
        let defaultPlan = try #require(defaultEngine.starts.last)
        defaultStore.didReceiveImageToolCall(handle: defaultPlan,
            arguments: #"{"mode":"same_scene","size":"1024x1024","images":[{"prompt":"A synthetic mountain"}]}"#)
        defaultStore.didFinish(handle: defaultPlan, outcome: .completed(finishReason: "tool_calls"))
        let defaultImage = try #require(defaultEngine.starts.last)
        #expect(defaultImage.kind == .image)
        #expect(defaultImage.snapshot.body["width"] == .number(512))
        #expect(defaultImage.snapshot.body["height"] == .number(512))

        let customEngine = UniversalActionEngine()
        let customStore = makeStore(customEngine)
        let customChat = customStore.newChat()
        customStore.updateDraft(chatID: customChat) { $0.text = "Generate a wide mountain image at 1024x512" }
        #expect(customStore.send(chatID: customChat) == .started)
        let customPlan = try #require(customEngine.starts.last)
        customStore.didReceiveImageToolCall(handle: customPlan,
            arguments: #"{"mode":"same_scene","images":[{"prompt":"A synthetic wide mountain"}]}"#)
        customStore.didFinish(handle: customPlan, outcome: .completed(finishReason: "tool_calls"))
        let customImage = try #require(customEngine.starts.last)
        #expect(customImage.kind == .image)
        #expect(customImage.snapshot.body["width"] == .number(1024))
        #expect(customImage.snapshot.body["height"] == .number(512))
    }

    /// Applies only one exact dimension pair from the latest user request and uses it even when the LLM changes or omits size.
    @Test func imageActionResolutionMustComeFromCurrentUserRequest() throws {
        let modelInferred = try ImageActionPlan.parse(
            #"{"mode":"same_scene","size":"1024x1024","images":[{"prompt":"A mountain"}]}"#,
            nativeTool: true
        )
        #expect(modelInferred.applyingUserRequestedResolution(nil) == .images(["A mountain"], reply: ""))
        #expect(ImageActionPlan.explicitlyRequestedResolution(in: "Make a wide image 1024x512") == "1024x512")
        #expect(ImageActionPlan.explicitlyRequestedResolution(in: "Use a resolution of 1024 × 512") == "1024x512")
        #expect(ImageActionPlan.explicitlyRequestedResolution(in: "Use a 1024 by 512 image") == "1024x512")
        #expect(ImageActionPlan.explicitlyRequestedResolution(in: "Make a square image") == nil)
        #expect(ImageActionPlan.explicitlyRequestedResolution(in: "Compare 1024x512 and 768x512") == nil)

        let omittedByModel = try ImageActionPlan.parse(
            #"{"mode":"same_scene","images":[{"prompt":"A wide mountain"}]}"#,
            nativeTool: true
        ).applyingUserRequestedResolution("1024x512")
        #expect(omittedByModel == .images(["A wide mountain"], size: "1024x512", reply: ""))
    }

    /// Permits an explicit size on a repeated-image action while retaining the captured previous prompt.
    @Test func repeatPreviousPlanAcceptsResolutionOverride() throws {
        #expect(try ImageActionPlan.parse(
            #"{"mode":"repeat_previous","images":[],"count":2,"size":"1280x720"}"#,
            nativeTool: true
        ) == .repeatPrevious(2, size: "1280x720"))
    }

    /// Explicit retry reuses both the original chat request and its captured image endpoint despite later selection changes.
    @Test func retryKeepsToolDestinationAndOriginalRequest() throws {
        let engine = UniversalActionEngine()
        let store = makeStore(engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Generate a picture" }
        #expect(store.send(chatID: id) == .started)
        let first = try #require(engine.starts.last)
        store.didFinish(handle: first, outcome: .failed(ErrorNotice(message: "Synthetic failure", kind: .transport("request-failed"))))
        #expect(store.retry(chatID: id) == .started)
        let retry = try #require(engine.starts.last)
        #expect(retry.snapshot.body == first.snapshot.body)
        store.didReceiveImageToolCall(handle: retry, arguments: "{\"mode\":\"same_scene\",\"images\":[{\"prompt\":\"A red butterfly\"}]}")
        store.didFinish(handle: retry, outcome: .completed(finishReason: "tool_calls"))
        #expect(engine.starts.last?.kind == .image)
        #expect(engine.starts.last?.snapshot.providerID == LocalProviderPresets.zImageID)
    }

    /// Regenerating a text reply can execute an explicit tool decision without dropping its captured destination.
    @Test func regenerationRetainsActionContract() throws {
        let engine = UniversalActionEngine()
        let store = makeStore(engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Generate a picture" }
        #expect(store.send(chatID: id) == .started)
        let first = try #require(engine.starts.last)
        store.didAppend(handle: first, thought: nil, answer: "Which scene?")
        store.didFinish(handle: first, outcome: .completed(finishReason: "stop"))
        let message = try #require(store.chats[0].messages.last)
        #expect(store.regenerate(chatID: id, messageID: message.id) == .started)
        let regeneration = try #require(engine.starts.last)
        store.didReceiveImageToolCall(handle: regeneration, arguments: "{\"mode\":\"same_scene\",\"images\":[{\"prompt\":\"A red butterfly\"}]}")
        store.didFinish(handle: regeneration, outcome: .completed(finishReason: "tool_calls"))
        #expect(engine.starts.last?.kind == .image)
    }

    /// Current-settings regeneration of a planning result includes its original user instruction, despite normal context exclusion.
    @Test func currentSettingsPlanningRegenerationRestoresOriginalUserTurn() throws {
        let engine = UniversalActionEngine()
        let store = makeStore(engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Generate a picture of a red ant" }
        #expect(store.send(chatID: id) == .started)
        let first = try #require(engine.starts.last)
        store.didReceiveImageToolCall(handle: first, arguments: "{\"mode\":\"same_scene\",\"images\":[{\"prompt\":\"A red ant\"}]}")
        store.didFinish(handle: first, outcome: .completed(finishReason: "tool_calls"))
        let image = try #require(engine.starts.last)
        store.didFinish(handle: image, outcome: .failed(ErrorNotice(message: "Synthetic stop", kind: .transport("synthetic"))))
        #expect(store.regenerate(chatID: id, messageID: first.targetMessageID, useCurrentSettings: true) == .started)
        let request = try #require(engine.starts.last)
        let body = String(decoding: try RequestBuilder().encode(request.snapshot.body), as: UTF8.self)
        #expect(body.contains("Generate a picture of a red ant"))
        #expect(request.snapshot.body["tools"] != nil)
    }

    /// Builds an isolated real serializer/store with only synthetic local provider settings.
    private func makeStore(_ engine: UniversalActionEngine, mode: ImageActionMode = .nativeTools) -> ChatsStore {
        var settings = LocalProviderPresets.settings
        for index in settings.providers.indices { settings.providers[index].imageActionMode = mode }
        return ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
    }
}

/// Records admissions while tests explicitly deliver completed text, decisions and cancellation acknowledgements.
@MainActor
private final class UniversalActionEngine: OperationEngine {
    var starts: [OperationHandle] = []
    /// Captures immutable inputs for assertions without starting network work.
    func start(handle: OperationHandle, observer: any OperationObserver) { starts.append(handle) }
    /// Cancellation acknowledgement is delivered by the test to exercise late-callback guards.
    func cancel(chatID: UUID) {}
}
