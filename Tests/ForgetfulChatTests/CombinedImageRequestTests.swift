// CombinedImageRequestTests.swift — deterministic prompt-writing to image-generation transitions and cancellation boundaries.
import Foundation
import Testing
@testable import ForgetfulChat

/// Checks explicitly authorized two-model requests without networking, filesystem output or shared settings.
@MainActor
struct CombinedImageRequestTests {
    /// Uses the user's compound example but keeps ordinary, quoted and negated prompt requests on text only.
    @Test func compoundGrammarRequiresBothExplicitCommands() {
        #expect(ConversationalImageIntent.promptCompositionRequest("generate one prompt for an ant drinking caffe, generate image") == "generate one prompt for an ant drinking caffe")
        #expect(ConversationalImageIntent.promptCompositionRequest("Write a prompt for a bird, then generate an image!") == "Write a prompt for a bird")
        for text in ["generate one prompt for an ant", "Do not generate one prompt for an ant, generate image",
                     "\"generate one prompt for an ant, generate image\"", "How to write a prompt for an ant, generate image"] {
            #expect(ConversationalImageIntent.promptCompositionRequest(text) == nil)
        }
    }

    /// Captures the chosen image destination at Send and starts exactly once from the completed answer, preserving a newer draft.
    @Test func completedPromptStartsCapturedImageOnce() throws {
        let box = CombinedSettingsBox()
        box.settings.defaultImageProviderID = LocalProviderPresets.imageID
        let engine = CombinedImageEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { box.settings }, engine: engine)
        let id = store.newChat()
        let command = "generate one prompt for an ant drinking caffe, generate image"
        store.updateDraft(chatID: id) { $0.text = command }
        #expect(store.send(chatID: id) == .started)
        let chat = try #require(engine.starts.last)
        #expect(chat.kind == .chat)
        let encoded = String(decoding: try RequestBuilder().encode(chat.snapshot.body), as: UTF8.self)
        #expect(encoded.contains("Interpret the current user request together with the eligible conversation"))
        #expect(encoded.contains(command))
        #expect(chat.snapshot.body["tools"] != nil)
        #expect(store.chats[0].messages[0].answerText == command)
        store.updateDraft(chatID: id) { $0.text = "a new unsent draft" }
        box.settings.imageProvider?.baseURL = "https://changed.example.invalid"
        store.didAppend(handle: chat, thought: "Do not send this thought", answer: nil)
        try finishImageToolPlan(["A tiny ant sipping coffee from a porcelain cup."], handle: chat, store: store)
        #expect(engine.starts.count == 2)
        let image = try #require(engine.starts.last)
        #expect(image.kind == .image)
        #expect(image.snapshot.baseURL.absoluteString == LocalProviderPresets.image.baseURL)
        #expect(image.snapshot.body["prompt"] == .string("A tiny ant sipping coffee from a porcelain cup."))
        #expect(image.snapshot.body["messages"] == nil)
        #expect(store.chats[0].draft.text == "a new unsent draft")
        #expect(store.chats[0].messages.contains { $0.role == .user && $0.operationKind == .image })
        store.didFinish(handle: chat, outcome: .completed(finishReason: "stop"))
        #expect(engine.starts.count == 2)
    }

    /// Stop, failure, empty output, truncation, chat deletion and session end cannot admit an image request.
    @Test func incompleteOrCancelledPromptsNeverStartImages() throws {
        for scenario in ["stop", "failure", "empty", "length", "delete", "end"] {
            let engine = CombinedImageEngine()
            let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { LocalProviderPresets.settings }, engine: engine)
            let id = store.newChat()
            store.updateDraft(chatID: id) { $0.text = "generate one prompt for an ant drinking caffe, generate image" }
            #expect(store.send(chatID: id) == .started)
            let handle = try #require(engine.starts.last)
            store.didAppend(handle: handle, thought: "secret thought", answer: scenario == "empty" ? nil : "partial prompt")
            switch scenario {
            case "stop": store.stop(chatID: id)
            case "delete": store.deleteChat(chatID: id)
            case "end": store.endSession()
            case "failure": store.didFinish(handle: handle, outcome: .failed(.init(message: "Synthetic failure", kind: .transport("synthetic"))))
            case "length": store.didFinish(handle: handle, outcome: .completed(finishReason: "length"))
            default: store.didFinish(handle: handle, outcome: .completed(finishReason: "stop"))
            }
            store.didFinish(handle: handle, outcome: .completed(finishReason: "stop"))
            #expect(engine.starts.count == 1)
        }
    }

    /// Missing image configuration exposes no generation tool and still permits an ordinary explanatory LLM response.
    @Test func missingImageConfigurationExposesNoTool() throws {
        var settings = LocalProviderPresets.settings
        settings.imageProvider = nil
        settings.additionalImageProviders = []
        settings.defaultImageProviderID = nil
        let engine = CombinedImageEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
        let id = store.newChat()
        let command = "generate one prompt for an ant drinking caffe, generate image"
        store.updateDraft(chatID: id) { $0.text = command }
        #expect(store.send(chatID: id) == .started)
        let request = try #require(engine.starts.last)
        #expect(request.kind == .chat)
        #expect(request.snapshot.body["tools"] == nil)
        store.didAppend(handle: request, thought: nil, answer: "Configure an image provider to generate this image.")
        store.didFinish(handle: request, outcome: .completed(finishReason: "stop"))
        #expect(engine.starts.count == 1)
    }

}

/// Supplies mutable settings to prove a pending follow-up does not reroute after editing.
@MainActor private final class CombinedSettingsBox {
    var settings = LocalProviderPresets.settings
}

/// Captures admissions while tests explicitly drive terminal callbacks and stale deliveries.
@MainActor private final class CombinedImageEngine: OperationEngine {
    var starts: [OperationHandle] = []
    /// Records one admitted request without starting service work.
    func start(handle: OperationHandle, observer: any OperationObserver) { starts.append(handle) }
    /// No asynchronous work is retained by this fixture.
    func cancel(chatID: UUID) {}
}
