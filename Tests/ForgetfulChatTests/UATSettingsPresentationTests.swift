// UATSettingsPresentationTests.swift — exercises provider menu identities and draft-backed thought visibility controls.
import Foundation
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Covers the settings actions used to manage independent image profiles without overwriting committed values.
@MainActor
struct UATSettingsPresentationTests {
    /// Adding two image services selects distinct profiles and editing one does not replace the other.
    @Test func imageMenuAddsIndependentProfiles() throws {
        let store = SettingsStore(repository: UATPresentationRepository())
        store.loadFromRepository()
        let firstSelection = addSettingsProvider(.image, to: store)
        let first = try #require(store.draftSettings.allImageProviders.first)
        let secondSelection = addSettingsProvider(.image, to: store)
        let second = try #require(store.draftSettings.allImageProviders.last)
        #expect(firstSelection == .image(first.id))
        #expect(secondSelection == .image(second.id))
        #expect(first.id != second.id)
        #expect(store.draftSettings.allImageProviders.count == 2)
        var edit = second
        edit.name = "Second synthetic service"
        edit.modelID = "synthetic-image-model"
        store.updateImageProvider(edit)
        #expect(store.imageProviderDraft(id: first.id) == first)
        #expect(store.imageProviderDraft(id: second.id) == edit)
        #expect(store.current.allImageProviders.isEmpty)
        store.cancelDraft()
        #expect(store.draftSettings.allImageProviders.isEmpty)
    }

    /// The local image preset can coexist with a configured custom profile and repeats reuse the same row.
    @Test func localImagePresetPreservesCustomService() throws {
        let store = SettingsStore(repository: UATPresentationRepository())
        store.loadFromRepository()
        _ = addSettingsProvider(.image, to: store)
        var custom = try #require(store.draftSettings.allImageProviders.first)
        custom.name = "Synthetic custom service"
        custom.baseURL = "https://images.example.invalid/v1"
        custom.modelID = "image-model"
        custom.auth = AuthConfig(mode: .bearer, secret: "synthetic-token")
        store.updateImageProvider(custom)
        let selection = addSettingsProvider(.stableDiffusion, to: store)
        #expect(selection == .image(LocalProviderPresets.imageID))
        #expect(addSettingsProvider(.stableDiffusion, to: store) == selection)
        #expect(store.draftSettings.allImageProviders.count == 2)
        #expect(store.imageProviderDraft(id: custom.id) == custom)
        store.removeImageProvider(id: LocalProviderPresets.imageID)
        #expect(store.draftSettings.allImageProviders == [custom])
    }

    /// Adding Z-Image Turbo reuses the configured endpoint and selects it as the image-generation default.
    @Test func zImagePresetBecomesDefault() throws {
        let store = SettingsStore(repository: UATPresentationRepository())
        store.loadFromRepository()
        let selection = addSettingsProvider(.zImageTurbo, to: store)
        #expect(selection == .image(LocalProviderPresets.zImageID))
        #expect(store.draftSettings.allImageProviders == [LocalProviderPresets.zImage])
        #expect(store.draftSettings.defaultImageProviderID == LocalProviderPresets.zImageID)
        #expect(store.draftSettings.resolvedDefaultImageProviderID == LocalProviderPresets.zImageID)
        #expect(addSettingsProvider(.zImageTurbo, to: store) == selection)
        #expect(store.draftSettings.allImageProviders.count == 1)
    }

    /// Thought visibility previews remain draft-backed and persist only after an explicit settings Save.
    @Test func thoughtVisibilityUsesSaveAndCancel() async throws {
        let store = SettingsStore(repository: UATPresentationRepository())
        store.loadFromRepository()
        #expect(!store.appearanceValues.hideThoughtsByDefault)
        store.beginDraft()
        var appearance = store.appearanceValues
        appearance.hideThoughtsByDefault = true
        store.updateAppearance(appearance)
        #expect(store.appearanceValues.hideThoughtsByDefault)
        #expect(!store.current.appearance.hideThoughtsByDefault)
        store.cancelDraft()
        #expect(!store.appearanceValues.hideThoughtsByDefault)
        store.beginDraft()
        store.updateAppearance(appearance)
        _ = try await store.commit(chatSelections: [], deletionChoices: [:])
        #expect(store.current.appearance.hideThoughtsByDefault)
    }
}

/// In-memory fixture repository used to avoid host settings and provider requests in settings action checks.
private final class UATPresentationRepository: ConfigRepository, @unchecked Sendable {
    /// Supplies an empty valid fixture so additions are explicit within each test.
    func load() -> ConfigLoadState { .loaded(.initial) }
    /// Accepts only the test's explicit settings commit without touching disk.
    func save(_ settings: AppSettings) async throws {}
    /// Resets no host state because this fixture has no persisted storage.
    func resetToDefaults() async throws {}
    /// Has no temporary storage to clean.
    func cleanStaleTempFiles() {}
}
