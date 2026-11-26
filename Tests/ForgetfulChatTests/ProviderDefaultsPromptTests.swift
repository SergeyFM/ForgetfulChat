// ProviderDefaultsPromptTests.swift — default-provider migration and openly configured system-instruction regressions.
import Foundation
import Testing
@testable import ForgetfulChat

/// Verifies exclusive per-type defaults, compatible loading and visible instruction composition without networking.
@MainActor
struct ProviderDefaultsPromptTests {
    /// A legacy config gains editable prompt defaults and nil explicit identities without a schema-version change.
    @Test func legacySettingsDecodeWithVisibleInstructionDefaults() throws {
        var settings = AppSettings.initial
        settings.providers = [LocalProviderPresets.chat]
        settings.imageProvider = LocalProviderPresets.image
        let data = try JSONEncoder().encode(settings)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for key in ["defaultChatProviderID", "defaultImageProviderID", "globalSystemPrompt", "imagePromptInstructions"] {
            object.removeValue(forKey: key)
        }
        let legacy = try JSONSerialization.data(withJSONObject: object)
        let restored = try JSONDecoder().decode(AppSettings.self, from: legacy)
        #expect(restored == settings)
        #expect(restored.globalSystemPrompt.isEmpty)
        #expect(restored.imagePromptInstructions == AppSettings.defaultImagePromptInstructions)
        #expect(restored.resolvedDefaultChatProviderID == LocalProviderPresets.chatID)
        #expect(restored.resolvedDefaultImageProviderID == LocalProviderPresets.imageID)
    }

    /// Default choices override list order and preserve each provider's selected supported model.
    @Test func exclusiveDefaultsDetermineFirstSelectionAndRoundTrip() throws {
        var settings = LocalProviderPresets.settings
        var second = LocalProviderPresets.chat
        second.id = UUID()
        second.name = "Another chat provider"
        second.models = [ModelEntry(id: "first-model", chat: .supported), ModelEntry(id: "selected-model", chat: .supported)]
        second.selectedModelID = "selected-model"
        settings.providers.insert(second, at: 0)
        var image = LocalProviderPresets.image
        image.id = UUID()
        image.name = "Another image provider"
        settings.additionalImageProviders = [image]
        #expect(firstChatSelection(in: settings)?.providerID == LocalProviderPresets.chatID)
        settings.defaultChatProviderID = second.id
        settings.defaultImageProviderID = image.id
        #expect(firstChatSelection(in: settings)?.providerID == second.id)
        #expect(firstChatSelection(in: settings)?.modelID == "selected-model")
        #expect(settings.resolvedDefaultImageProviderID == image.id)
        let restored = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(restored == settings)
        #expect(restored.defaultChatProviderID == second.id)
        #expect(restored.defaultImageProviderID == image.id)
    }

    /// Preset supplementation preserves renamed/credential-bearing matching profiles and only supplies absent identities.
    @Test func localDefaultsReuseConfiguredEndpointsAndKeepExplicitChoices() {
        var settings = AppSettings.initial
        var localChat = LocalProviderPresets.chat
        localChat.id = UUID()
        localChat.name = "My local chat"
        localChat.auth = AuthConfig(mode: .bearer, secret: "synthetic-test-token")
        var customImage = ImageProviderConfig(name: "Existing custom image")
        customImage.modelID = "synthetic-image-model"
        settings.providers = [localChat]
        settings.imageProvider = customImage
        let supplemented = LocalProviderPresets.addingMissing(to: settings)
        #expect(supplemented.providers == [localChat])
        #expect(supplemented.imageProvider == customImage)
        #expect(supplemented.additionalImageProviders == [LocalProviderPresets.image, LocalProviderPresets.zImage])
        #expect(supplemented.defaultChatProviderID == localChat.id)
        #expect(supplemented.defaultImageProviderID == LocalProviderPresets.zImageID)
        var explicit = supplemented
        explicit.defaultImageProviderID = customImage.id
        #expect(LocalProviderPresets.addingMissing(to: explicit) == explicit)
    }

    /// Global instructions combine with the provider or chat scope; image-task instructions are not hidden in ordinary requests.
    @Test func requestIncludesOnlyVisibleGlobalAndEffectiveScopedPrompt() throws {
        var settings = LocalProviderPresets.settings
        settings.globalSystemPrompt = "Visible global instruction."
        settings.imagePromptInstructions = "Visible image task instruction."
        settings.providers[0].systemPrompt = "Visible provider instruction."
        let provider = settings.providers[0]
        var chat = Chat(id: UUID(), title: "Synthetic chat", manuallyNamed: true,
            providerID: provider.id, modelID: provider.selectedModelID,
            systemOverride: "Visible chat override.",
            messages: [Message(id: UUID(), role: .user, parts: [.answer("hi")], state: .completed)],
            draft: ComposerState(text: "", attachments: [], rejections: []))
        let overridden = try RequestBuilder().buildChatRequest(chat: chat, provider: provider, settings: settings)
        guard case .array(let overrideMessages) = overridden.body["messages"],
              case .object(let overrideSystem)? = overrideMessages.first else {
            Issue.record("Expected visible system instruction before user turn")
            return
        }
        #expect(overrideSystem["content"] == .string("Visible global instruction.\n\nVisible chat override."))
        chat.systemOverride = nil
        let inherited = try RequestBuilder().buildChatRequest(chat: chat, provider: provider, settings: settings)
        let encoded = String(decoding: try RequestBuilder().encode(inherited.body), as: UTF8.self)
        #expect(encoded.contains("Visible provider instruction."))
        #expect(encoded.contains("Visible global instruction."))
        #expect(!encoded.contains("Visible image task instruction."))
    }

    /// Default changes commit only on Save; Cancel and provider removal preserve valid reference boundaries.
    @Test func defaultDraftSaveCancelAndRemovalAreCoherent() async throws {
        let repository = DefaultPromptRepository()
        let store = SettingsStore(repository: repository)
        store.loadFromRepository()
        store.beginDraft()
        var extraChat = LocalProviderPresets.chat
        extraChat.id = UUID()
        var extraImage = LocalProviderPresets.image
        extraImage.id = UUID()
        store.updateDraft {
            $0.providers.append(extraChat)
            $0.additionalImageProviders.append(extraImage)
            $0.defaultChatProviderID = extraChat.id
            $0.defaultImageProviderID = extraImage.id
            $0.globalSystemPrompt = "Saved visible instruction."
        }
        #expect(store.current.defaultChatProviderID == LocalProviderPresets.chatID)
        _ = try await store.commit(chatSelections: [], deletionChoices: [:])
        #expect(store.current.defaultChatProviderID == extraChat.id)
        #expect(store.current.defaultImageProviderID == extraImage.id)
        store.beginDraft()
        store.updateDraft { $0.defaultChatProviderID = LocalProviderPresets.chatID; $0.globalSystemPrompt = "Canceled" }
        store.cancelDraft()
        #expect(store.current.defaultChatProviderID == extraChat.id)
        #expect(store.current.globalSystemPrompt == "Saved visible instruction.")
        store.beginDraft()
        store.updateDraft { $0.providers.removeAll { $0.id == extraChat.id } }
        store.removeImageProvider(id: extraImage.id)
        #expect(store.draftSettings.defaultChatProviderID == nil)
        #expect(store.draftSettings.defaultImageProviderID == nil)
        #expect(store.issues.isEmpty)
        store.updateDraft { $0.defaultChatProviderID = UUID() }
        #expect(store.issues.contains("Default chat provider is not configured."))
    }
}

/// Holds only synthetic settings and accepts explicit commits without touching a filesystem.
private final class DefaultPromptRepository: ConfigRepository, @unchecked Sendable {
    /// Supplies credential-free local presets with explicit default identities.
    func load() -> ConfigLoadState { .loaded(LocalProviderPresets.settings) }
    /// Does not persist this isolated test configuration.
    func save(_ settings: AppSettings) async throws {}
    /// Has no persistent state to reset.
    func resetToDefaults() async throws {}
    /// Creates no temporary settings files.
    func cleanStaleTempFiles() {}
}
