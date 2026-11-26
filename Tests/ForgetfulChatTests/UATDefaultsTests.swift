// UATDefaultsTests.swift — distribution presets apply only on first launch and never change saved profiles.
import Foundation
import Testing
@testable import ForgetfulChat

/// Verifies first-launch defaults are opt-in, saved settings remain exact and startup never writes.
@MainActor
struct UATDefaultsTests {
    /// Fresh UAT installs have local providers, while ordinary schema defaults remain empty.
    @Test func absentSettingsUsePresetsWithoutWriting() {
        let repository = UATDefaultsRepository(loadResult: .absent)
        let store = SettingsStore(repository: repository, initialSettings: LocalProviderPresets.settings)
        store.loadFromRepository()
        #expect(store.current.providers.first?.id == LocalProviderPresets.chatID)
        #expect(store.imageProviderCurrent?.apiFormat == .stableDiffusion)
        #expect(store.issues.isEmpty)
        #expect(repository.saveCount == 0)
        #expect(AppSettings.initial.providers.isEmpty)
    }

    /// Saved settings and recovery files take precedence over bundled UAT defaults.
    @Test func existingSettingsAndRecoveryArePreserved() {
        let loaded = SettingsStore(repository: UATDefaultsRepository(loadResult: .loaded(.initial)),
                                   initialSettings: LocalProviderPresets.settings)
        loaded.loadFromRepository()
        #expect(loaded.current == .initial)
        let recovery = SettingsStore(repository: UATDefaultsRepository(loadResult: .recovery(.malformedJSON)),
                                     initialSettings: LocalProviderPresets.settings)
        recovery.loadFromRepository()
        #expect(!recovery.networkingEnabled)
        #expect(recovery.current == .initial)
    }

    /// Saved settings remain a complete replacement even when distribution presets are enabled.
    @Test func loadedSettingsRemainExactWithoutWriting() throws {
        var saved = AppSettings.initial
        var mock = ProviderConfig(name: "Mock", baseURL: "http://127.0.0.1:6543/v1")
        mock.models = [ModelEntry(id: "synthetic", chat: .supported, isManual: true)]
        mock.selectedModelID = "synthetic"
        mock.auth = AuthConfig(mode: .bearer, secret: "synthetic-test-token")
        saved.providers = [mock]
        let repository = UATDefaultsRepository(loadResult: .loaded(saved))
        let store = SettingsStore(repository: repository, includeLocalProviders: true)
        store.loadFromRepository()
        #expect(store.current == saved)
        #expect(store.imageProviderCurrent == nil)
        if case .loaded(let repositorySettings) = store.loadState {
            #expect(repositorySettings == saved)
        } else {
            Issue.record("Expected original loaded repository settings")
        }
        #expect(store.draft == nil)
        #expect(store.issues.isEmpty)
        #expect(repository.saveCount == 0)
        store.loadFromRepository()
        #expect(store.current.providers == [mock])
        #expect(repository.saveCount == 0)
    }

    /// Startup preserves customized local auth, endpoint and selected image provider exactly.
    @Test func startupPreservesCustomizedProfilesAndRecovery() {
        var saved = LocalProviderPresets.settings
        saved.providers[0].name = "Customized Qwen"
        saved.providers[0].baseURL = "http://127.0.0.1:6544/v1"
        saved.providers[0].auth = AuthConfig(mode: .bearer, secret: "synthetic-local-token")
        saved.imageProvider?.name = "Custom Image"
        saved.imageProvider?.baseURL = "http://127.0.0.1:6545"
        let repository = UATDefaultsRepository(loadResult: .loaded(saved))
        let store = SettingsStore(repository: repository, includeLocalProviders: true)
        store.loadFromRepository()
        #expect(store.current == saved)
        #expect(repository.saveCount == 0)
        let recoveryRepository = UATDefaultsRepository(loadResult: .recovery(.malformedJSON))
        let recovery = SettingsStore(repository: recoveryRepository, includeLocalProviders: true)
        recovery.loadFromRepository()
        #expect(recovery.current == .initial)
        #expect(!recovery.networkingEnabled)
        #expect(recoveryRepository.saveCount == 0)
    }

    /// Editing startup-supplied profiles remains isolated from the network configuration until explicit Save.
    @Test func startupProviderDraftCancelPreservesCommittedProfiles() {
        let repository = UATDefaultsRepository(loadResult: .loaded(LocalProviderPresets.settings))
        let store = SettingsStore(repository: repository, includeLocalProviders: true)
        store.loadFromRepository()
        let committed = store.current
        store.beginDraft()
        store.updateDraft { $0.providers[0].name = "Unsaved edit" }
        #expect(store.current == committed)
        store.cancelDraft()
        #expect(store.draftSettings == committed)
        #expect(repository.saveCount == 0)
    }
}

/// Isolates first-launch behavior and counts writes without touching host settings.
private final class UATDefaultsRepository: ConfigRepository, @unchecked Sendable {
    let loadResult: ConfigLoadState
    private(set) var saveCount = 0
    /// Supplies the exact absent, loaded or recovery state for this scenario.
    init(loadResult: ConfigLoadState) { self.loadResult = loadResult }
    /// Returns the synthetic load state without disk access.
    func load() -> ConfigLoadState { loadResult }
    /// Counts explicit commits without retaining settings or credentials.
    func save(_ settings: AppSettings) async throws { saveCount += 1 }
    /// Accepts explicit resets without disk access.
    func resetToDefaults() async throws {}
    /// Has no temporary files to clean.
    func cleanStaleTempFiles() {}
}
