// ProviderStartupIntegrationTests.swift — validates legacy settings through the production shell and chat selection.
import Foundation
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Exercises exact saved-profile startup without accessing personal settings or live services.
@MainActor
struct ProviderStartupIntegrationTests {
    /// A Mock-only saved configuration stays exact and preserves draft/Save boundaries.
    @Test func loadedSettingsDoNotResurrectMissingProviders() async throws {
        var settings = AppSettings.initial
        var mock = ProviderConfig(name: "Mock", baseURL: "http://127.0.0.1:19999/v1")
        mock.models = [ModelEntry(id: "mock-model", chat: .supported, isManual: true)]
        mock.selectedModelID = "mock-model"
        settings.providers = [mock]
        let repository = ProviderStartupRepository(settings: settings)
        let shell = AppShellModel(repository: repository, initialSettings: LocalProviderPresets.settings,
                                  includeLocalProviders: true)
        let configured = try #require(shell.settingsStore.current.providers.first)
        #expect(shell.settingsStore.current == settings)
        #expect(shell.settingsStore.current.providers.first == mock)
        #expect(shell.settingsStore.imageProviderCurrent == nil)
        let id = shell.newChat()
        shell.chatsStore.setSelection(chatID: id, providerID: configured.id, modelID: configured.selectedModelID)
        let chat = try #require(shell.chatsStore.chats.first { $0.id == id })
        #expect(chatSelectionValid(chat, in: shell.settingsStore.current))
        #expect(repository.saveCount == 0)
        shell.settingsStore.beginDraft()
        shell.settingsStore.updateDraft { $0.providers.removeAll { $0.id == configured.id } }
        #expect(shell.settingsStore.current.providers.contains { $0.id == configured.id })
        shell.settingsStore.cancelDraft()
        #expect(shell.settingsStore.draftSettings.providers.contains { $0.id == configured.id })
        shell.settingsStore.beginDraft()
        _ = try await shell.settingsStore.commit(chatSelections: [], deletionChoices: [:])
        #expect(repository.saveCount == 1)
    }
}

/// Returns synthetic saved settings and counts only explicit settings writes.
private final class ProviderStartupRepository: ConfigRepository, @unchecked Sendable {
    let settings: AppSettings
    private(set) var saveCount = 0
    /// Retains only the credential-free fixture supplied by this test.
    init(settings: AppSettings) { self.settings = settings }
    /// Loads the fixture without reading a file.
    func load() -> ConfigLoadState { .loaded(settings) }
    /// Counts an explicit commit without writing a file.
    func save(_ settings: AppSettings) async throws { saveCount += 1 }
    /// Accepts an explicit reset without touching disk.
    func resetToDefaults() async throws {}
    /// No temporary files exist in this repository.
    func cleanStaleTempFiles() {}
}
