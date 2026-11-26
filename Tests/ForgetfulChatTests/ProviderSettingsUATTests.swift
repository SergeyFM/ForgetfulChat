// ProviderSettingsUATTests.swift — synthetic regressions for typed provider additions and isolated settings edits.
import Foundation
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Verifies the provider-menu operations used by the Settings list/detail interface.
@Suite(.serialized)
@MainActor
struct ProviderSettingsUATTests {
    /// Preset choices add only their selected provider and keep request settings unchanged until Save.
    @Test
    func presetChoicesAreIndependentDraftTransactions() async throws {
        let store = SettingsStore(repository: ProviderSettingsRepository())
        store.loadFromRepository()
        #expect(addSettingsProvider(.localChat, to: store) == .chat(LocalProviderPresets.chatID))
        #expect(store.draftSettings.providers == [LocalProviderPresets.chat])
        #expect(store.imageProviderDraft == nil)
        #expect(store.current.providers.isEmpty)
        #expect(addSettingsProvider(.stableDiffusion, to: store) == .image(LocalProviderPresets.imageID))
        #expect(store.imageProviderDraft == LocalProviderPresets.image)
        #expect(store.imageProviderCurrent == nil)
        store.cancelDraft()
        #expect(store.current.providers.isEmpty)
        #expect(store.imageProviderDraft == nil)
        _ = addSettingsProvider(.localChat, to: store)
        _ = addSettingsProvider(.stableDiffusion, to: store)
        _ = try await store.commit(chatSelections: [], deletionChoices: [:])
        #expect(store.current.providers == [LocalProviderPresets.chat])
        #expect(store.imageProviderCurrent == LocalProviderPresets.image)
    }

    /// Repeated preset choices reuse matching endpoints and never replace configured credentials or image settings.
    @Test
    func presetChoicesPreserveConfiguredProviders() throws {
        let store = SettingsStore(repository: ProviderSettingsRepository())
        store.loadFromRepository()
        var chat = LocalProviderPresets.chat
        chat.id = UUID()
        chat.name = "My Qwen"
        chat.baseURL += "/"
        chat.auth = AuthConfig(mode: .bearer, secret: "synthetic-test-token")
        store.beginDraft()
        store.updateDraft { $0.providers = [chat] }
        #expect(addSettingsProvider(.localChat, to: store) == .chat(chat.id))
        #expect(addSettingsProvider(.localChat, to: store) == .chat(chat.id))
        #expect(store.draftSettings.providers == [chat])
        var image = ImageProviderConfig()
        image.name = "Existing image service"
        image.baseURL = "https://images.example.invalid/v1"
        store.updateImageProvider(image)
        #expect(addSettingsProvider(.stableDiffusion, to: store) == .image(LocalProviderPresets.imageID))
        #expect(store.draftSettings.allImageProviders.contains(image))
        #expect(store.draftSettings.allImageProviders.contains { $0.id == LocalProviderPresets.imageID })
    }

    /// New chat providers have unique selectable identities and permit discovery before any model is added.
    @Test
    func chatAdditionRevealsUniqueProviderWithoutInvalidBlankModel() throws {
        let store = SettingsStore(repository: ProviderSettingsRepository())
        store.loadFromRepository()
        let firstSelection = addSettingsProvider(.chat, to: store)
        let secondSelection = addSettingsProvider(.chat, to: store)
        let providers = store.draftSettings.providers
        #expect(providers.count == 2)
        #expect(firstSelection == .chat(providers[0].id))
        #expect(secondSelection == .chat(providers[1].id))
        #expect(providers[0].id != providers[1].id)
        #expect(providers.allSatisfy { $0.models.isEmpty && $0.selectedModelID == nil })
        #expect(store.issues.isEmpty)
        #expect(store.committed.providers.isEmpty)
    }

    /// Image additions create separate selectable profiles and preserve previously edited values.
    @Test
    func imageAdditionPreservesExistingImageProvider() throws {
        let store = SettingsStore(repository: ProviderSettingsRepository())
        store.loadFromRepository()
        let first = addSettingsProvider(.image, to: store)
        var image = try #require(store.imageProviderDraft)
        #expect(first == .image(image.id))
        image.name = "Synthetic image provider"
        image.modelID = "synthetic-image-model"
        store.updateImageProvider(image)
        let second = addSettingsProvider(.image, to: store)
        #expect(second != first)
        #expect(store.draftSettings.allImageProviders.count == 2)
        #expect(store.draftSettings.allImageProviders.contains(image))
        #expect(store.imageProviderCurrent == nil)
    }

    /// Cancel discards added providers while an explicit Save adopts the new provider for networking.
    @Test
    func providerAdditionRespectsCancelAndSave() async throws {
        let store = SettingsStore(repository: ProviderSettingsRepository())
        store.loadFromRepository()
        _ = addSettingsProvider(.chat, to: store)
        _ = addSettingsProvider(.image, to: store)
        store.cancelDraft()
        #expect(store.draftSettings.providers.isEmpty)
        #expect(store.imageProviderDraft == nil)
        let selection = addSettingsProvider(.chat, to: store)
        let provider = try #require(store.draftSettings.providers.first)
        #expect(selection == .chat(provider.id))
        _ = try await store.commit(chatSelections: [], deletionChoices: [:])
        #expect(store.current.providers.map(\.id) == [provider.id])
        #expect(store.draft == nil)
    }
}

/// In-memory repository seam: provider editor tests never read or write real settings or credentials.
private final class ProviderSettingsRepository: ConfigRepository, @unchecked Sendable {
    /// Returns empty settings to isolate each provider-menu scenario from local presets.
    func load() -> ConfigLoadState { .loaded(.initial) }
    /// Accepts the settings transaction without creating any filesystem artifacts.
    func save(_ settings: AppSettings) async throws {}
    /// Accepts an explicit reset without modifying the host's settings.
    func resetToDefaults() async throws {}
    /// Has no persistent temporary files to clean.
    func cleanStaleTempFiles() {}
}
