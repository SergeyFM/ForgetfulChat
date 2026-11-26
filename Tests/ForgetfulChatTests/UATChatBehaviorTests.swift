// UATChatBehaviorTests.swift — synthetic regressions for inherited selections, multiple image profiles and optional presentation settings.
import Foundation
import Testing
@testable import ForgetfulChat

/// Checks observable settings and immutable request behavior without live providers or personal files.
@MainActor
struct UATChatBehaviorTests {
    /// Legacy settings decode with thoughts visible and retain their original primary image provider.
    @Test func legacySettingsRetainPrimaryAndVisibleThoughts() throws {
        var settings = LocalProviderPresets.settings
        settings.defaultImageProviderID = LocalProviderPresets.imageID
        let encoded = try JSONEncoder().encode(settings)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "additionalImageProviders")
        var appearance = try #require(object["appearance"] as? [String: Any])
        appearance.removeValue(forKey: "hideThoughtsByDefault")
        object["appearance"] = appearance
        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded.imageProvider == settings.imageProvider)
        #expect(decoded.additionalImageProviders.isEmpty)
        #expect(!decoded.appearance.hideThoughtsByDefault)
        #expect(ConfigValidator.validateSettings(decoded).isEmpty)
    }

    /// New chats inherit the displayed conversation's LLM/model and image selection without copying content.
    @Test func newChatsInheritDisplayedProviderChoices() throws {
        var settings = LocalProviderPresets.settings
        var alternate = LocalProviderPresets.chat
        alternate.id = UUID()
        alternate.name = "Alternate chat"
        settings.providers.append(alternate)
        var image = LocalProviderPresets.image
        image.id = UUID()
        image.name = "Alternate image"
        settings.additionalImageProviders = [image]
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: UATChatEngine())
        let first = store.newChat()
        store.setSelection(chatID: first, providerID: alternate.id, modelID: alternate.selectedModelID)
        store.setImageProvider(chatID: first, providerID: image.id)
        store.updateDraft(chatID: first) { $0.text = "This draft stays in the first chat" }
        let second = store.newChat()
        let chat = try #require(store.chats.first { $0.id == second })
        #expect(chat.providerID == alternate.id)
        #expect(chat.modelID == alternate.selectedModelID)
        #expect(chat.imageProviderID == image.id)
        #expect(chat.messages.isEmpty && chat.draft.text.isEmpty)
        #expect(store.selectedImageProvider(chatID: second)?.id == image.id)
        store.select(chatID: first)
        store.setSelection(chatID: first, providerID: settings.providers[0].id, modelID: settings.providers[0].selectedModelID)
        let third = store.newChat()
        #expect(store.chats.first { $0.id == third }?.providerID == settings.providers[0].id)
    }

    /// Reply/selection actions use the exact chosen text and selected profile while preserving the pending composer.
    @Test func explicitPromptUsesSelectedImageProviderAndPreservesDraft() throws {
        var settings = LocalProviderPresets.settings
        var image = LocalProviderPresets.image
        image.id = UUID()
        image.baseURL = "http://127.0.0.1:1238"
        settings.additionalImageProviders = [image]
        let engine = UATChatEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
        let id = store.newChat()
        store.setImageProvider(chatID: id, providerID: image.id)
        store.updateDraft(chatID: id) { $0.text = "unsent composer text" }
        let selection = "  selected image prompt\nwith line break  "
        #expect(store.generateImage(chatID: id, prompt: selection) == .started)
        let operation = try #require(engine.starts.last)
        #expect(operation.snapshot.providerID == image.id)
        #expect(operation.snapshot.body["prompt"] == .string(selection))
        #expect(operation.snapshot.providerBaseURL.absoluteString == image.baseURL)
        #expect(store.chats[0].draft.text == "unsent composer text")
        store.didFinish(handle: operation, outcome: .failed(ErrorNotice(message: "Synthetic failure", kind: .transport("synthetic"))))
        settings.additionalImageProviders = []
        #expect(store.selectedImageProvider(chatID: id) == nil)
        guard case .localError = store.generateImage(chatID: id, prompt: selection) else {
            Issue.record("A deleted selected profile must not silently use the primary provider")
            return
        }
        guard case .localError = store.retry(chatID: id) else {
            Issue.record("Retry must reject a removed original image provider")
            return
        }
        #expect(engine.starts.count == 1)
    }

    /// The short natural follow-up resolves the latest successful answer without leaking private thoughts.
    @Test func generateThisImageUsesLastCompletedDescription() throws {
        let settings = LocalProviderPresets.settings
        let engine = UATChatEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Write an image prompt for a blue bicycle" }
        #expect(store.send(chatID: id) == .started)
        let descriptionOperation = try #require(engine.starts.last)
        store.didAppend(handle: descriptionOperation, thought: "private reasoning", answer: "A blue bicycle beside a brick wall.")
        store.didFinish(handle: descriptionOperation, outcome: .completed(finishReason: "stop"))
        store.updateDraft(chatID: id) { $0.text = "generate this image" }
        #expect(store.send(chatID: id) == .started)
        let preparation = try #require(engine.starts.last)
        #expect(preparation.kind == .chat)
        let body = String(decoding: try RequestBuilder().encode(preparation.snapshot.body), as: UTF8.self)
        #expect(body.contains("A blue bicycle beside a brick wall."))
        #expect(!body.contains("private reasoning"))
        try finishImageToolPlan(["A blue bicycle beside a brick wall."], handle: preparation, store: store)
        let imageOperation = try #require(engine.starts.last)
        #expect(imageOperation.kind == .image)
        #expect(imageOperation.snapshot.body["prompt"] == .string("A blue bicycle beside a brick wall."))
        #expect(ConversationalImageIntent.parse("generate this image!") == .previousDescription(additionalInstructions: ""))
        #expect(ConversationalImageIntent.parse("create that picture, in watercolor") == .previousDescription(additionalInstructions: "in watercolor"))
        #expect(ConversationalImageIntent.parse("generate this image prompt") == nil)
    }

    /// Draft image edits target an exact identity and persisted thought preferences survive encoding.
    @Test func multipleImageProfilesAndThoughtPreferenceRoundTrip() throws {
        let repository = UATChatRepository()
        var settings = LocalProviderPresets.settings
        settings.additionalImageProviders.removeAll { $0.id == LocalProviderPresets.zImageID }
        settings.defaultImageProviderID = LocalProviderPresets.imageID
        let store = SettingsStore(repository: repository, initialSettings: settings)
        store.loadFromRepository()
        store.beginDraft()
        var additional = LocalProviderPresets.image
        additional.id = UUID()
        additional.name = "Second image profile"
        store.addImageProvider(additional)
        additional.defaultSize = "768x768"
        store.updateImageProvider(additional)
        #expect(store.draftSettings.allImageProviders.count == 2)
        #expect(store.imageProviderDraft(id: additional.id)?.defaultSize == "768x768")
        #expect(store.imageProviderDraft?.id == LocalProviderPresets.imageID)
        var appearance = store.appearanceValues
        appearance.hideThoughtsByDefault = true
        store.updateAppearance(appearance)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(store.draftSettings))
        #expect(decoded.appearance.hideThoughtsByDefault)
        #expect(decoded.allImageProviders.count == 2)
        #expect(ConfigValidator.validateSettings(decoded).isEmpty)
        store.removeImageProvider(id: LocalProviderPresets.imageID)
        #expect(store.imageProviderDraft?.id == additional.id)
        #expect(store.draftSettings.additionalImageProviders.isEmpty)
        #expect(store.current.allImageProviders.count == 1)
    }

    /// Historical regeneration replays the captured request, retains later turns, and replaces only after success.
    @Test func historicalRegenerationKeepsLaterTurnsAndOriginalOnFailure() throws {
        let settings = LocalProviderPresets.settings
        let engine = UATChatEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "first historical question" }
        #expect(store.send(chatID: id) == .started)
        let originalRequest = try #require(engine.starts.last)
        store.didAppend(handle: originalRequest, thought: "", answer: "original historical answer")
        store.didFinish(handle: originalRequest, outcome: .completed(finishReason: "stop"))
        let historicalID = try #require(store.chats[0].messages.last?.id)
        store.updateDraft(chatID: id) { $0.text = "later question must not be sent to historical regeneration" }
        #expect(store.send(chatID: id) == .started)
        let laterRequest = try #require(engine.starts.last)
        store.didAppend(handle: laterRequest, thought: "", answer: "later answer remains visible")
        store.didFinish(handle: laterRequest, outcome: .completed(finishReason: "stop"))
        let laterTurns = Array(store.chats[0].messages.suffix(2))
        #expect(store.regenerate(chatID: id, messageID: historicalID) == .started)
        let retry = try #require(engine.starts.last)
        #expect(retry.snapshot.body == originalRequest.snapshot.body)
        #expect(store.chats[0].messages[1].answerText == "original historical answer")
        store.didAppend(handle: retry, thought: "", answer: "uncommitted failed replacement")
        store.didFinish(handle: retry, outcome: .failed(ErrorNotice(message: "Synthetic failure", kind: .transport("synthetic"))))
        #expect(store.chats[0].messages[1].answerText == "original historical answer")
        #expect(Array(store.chats[0].messages.suffix(2)).map(\.id) == laterTurns.map(\.id))
        #expect(store.chats[0].messages.last?.answerText == "later answer remains visible")
        #expect(store.regenerate(chatID: id, messageID: historicalID, useCurrentSettings: true) == .started)
        let current = try #require(engine.starts.last)
        #expect(current.snapshot.body == originalRequest.snapshot.body)
        store.didAppend(handle: current, thought: "", answer: "successful historical replacement")
        store.didFinish(handle: current, outcome: .completed(finishReason: "stop"))
        #expect(store.chats[0].messages[1].answerText == "successful historical replacement")
        #expect(Array(store.chats[0].messages.suffix(2)).map(\.id) == laterTurns.map(\.id))
        #expect(store.chats[0].messages.count == 4)
        guard case .localError = store.regenerate(chatID: id, messageID: UUID()) else {
            Issue.record("An unknown explicit target must not regenerate another message")
            return
        }
    }
}

/// Records operations while tests explicitly drive completion and cancellation state.
@MainActor
private final class UATChatEngine: OperationEngine {
    private(set) var starts: [OperationHandle] = []
    /// Captures one immutable admitted request without network side effects.
    func start(handle: OperationHandle, observer: any OperationObserver) { starts.append(handle) }
    /// Has no background work to cancel.
    func cancel(chatID: UUID) {}
}

/// Supplies absent settings so draft tests cannot touch real settings or credentials.
private final class UATChatRepository: ConfigRepository, @unchecked Sendable {
    /// Returns the explicit absent-state fixture.
    func load() -> ConfigLoadState { .absent }
    /// Accepts test commits without filesystem writes.
    func save(_ settings: AppSettings) async throws {}
    /// Has no persisted data to reset.
    func resetToDefaults() async throws {}
    /// Has no temporary files to remove.
    func cleanStaleTempFiles() {}
}
