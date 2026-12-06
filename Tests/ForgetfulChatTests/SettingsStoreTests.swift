// SettingsStoreTests.swift — fake-repository checks for settings recovery and draft transactions.
import Foundation
import Testing
@testable import ForgetfulChat

/// Tests committed/draft separation, deletion confirmation and repository failure behavior.
@MainActor
struct SettingsStoreTests {
    /// Creates a valid synthetic provider to exercise settings validation without network access.
    private func provider(_ id: UUID = UUID(), model: String = "synthetic-model") -> ProviderConfig {
        var result = ProviderConfig(id: id, name: "Synthetic")
        result.models = [ModelEntry(id: model, chat: .supported)]
        return result
    }

    /// Clear and import only replace the draft until commit; Cancel preserves saved settings and clear commit persists empty providers.
    @Test func clearAndImportRequireExplicitSave() async throws {
        var original = AppSettings.initial
        original.providers = [provider()]
        let repository = InMemoryConfigRepository(loadResult: .loaded(original))
        let store = SettingsStore(repository: repository)
        store.loadFromRepository()
        store.beginDraft()
        try store.clearDraft()
        #expect(store.draftSettings == .initial)
        #expect(store.committed == original)
        #expect(repository.saveCount == 0)
        store.cancelDraft()
        #expect(store.committed == original)
        store.beginDraft()
        var imported = original
        imported.providers[0].name = "Imported fixture"
        try store.importDraft(SettingsTransfer.encode(imported))
        #expect(store.draftSettings == imported)
        #expect(store.committed == original)
        #expect(repository.saveCount == 0)
        store.cancelDraft()
        store.beginDraft()
        try store.clearDraft()
        _ = try await store.commit(chatSelections: [], deletionChoices: [:])
        #expect(store.committed == .initial)
        #expect(repository.saveCount == 1)
        if case .loaded(let saved) = repository.load() { #expect(saved == .initial) }
        else { Issue.record("Expected saved cleared configuration") }
    }

    /// Header appearance saves survive Cancel without committing provider edits, including an invalid draft.
    @Test func headerThemeSavesOnlyAppearance() async throws {
        var original = AppSettings.initial
        original.providers = [provider()]
        let repository = InMemoryConfigRepository(loadResult: .loaded(original))
        let store = SettingsStore(repository: repository)
        store.loadFromRepository()
        store.beginDraft()
        store.updateDraft { $0.providers[0].name = "Unsaved"; $0.appearance.uiSize = 99 }
        try await store.persistColorScheme("dark")
        #expect(store.committed.appearance.colorScheme == .dark)
        #expect(store.committed.providers == original.providers)
        #expect(store.committed.appearance.uiSize == original.appearance.uiSize)
        #expect(store.draftSettings.providers[0].name == "Unsaved")
        #expect(store.draftSettings.appearance.uiSize == 99)
        store.cancelDraft()
        #expect(store.appearanceValues.colorScheme == "dark")
        let reloaded = SettingsStore(repository: repository)
        reloaded.loadFromRepository()
        #expect(reloaded.appearanceValues.colorScheme == "dark")
    }

    /// A failed immediate save preserves committed and preview themes and permits a later retry.
    @Test func headerThemeFailurePreservesDraft() async throws {
        let repository = InMemoryConfigRepository(loadResult: .loaded(.initial))
        let store = SettingsStore(repository: repository)
        store.loadFromRepository()
        store.beginDraft()
        store.updateDraft { $0.appearance.colorScheme = .light }
        let before = store.draftSettings
        repository.failSaves = true
        do { try await store.persistColorScheme("dark"); Issue.record("Expected write failure") }
        catch { }
        #expect(store.committed == .initial)
        #expect(store.draftSettings == before)
        #expect(!store.isSavingSettings)
        repository.failSaves = false
        try await store.persistColorScheme("dark")
        #expect(store.appearanceValues.colorScheme == "dark")
    }

    /// Recognizes a repository load state without requiring its associated-value enum to be Equatable.
    private func isRecovery(_ state: ConfigLoadState, problem: ConfigProblem) -> Bool {
        if case .recovery(problem) = state { true } else { false }
    }

    /// Verifies absent, loaded, and recovery states and the networking safety flag.
    @Test func testLoadStatesControlNetworking() {
        let absentRepository = InMemoryConfigRepository(loadResult: .absent)
        let absent = SettingsStore(repository: absentRepository)
        absent.loadFromRepository()
        #expect(absent.committed == .initial)
        #expect(absent.networkingEnabled)
        #expect(absent.recoveryProblem == nil)

        var loadedSettings = AppSettings.initial
        loadedSettings.providers = [provider()]
        let loaded = SettingsStore(repository: InMemoryConfigRepository(loadResult: .loaded(loadedSettings)))
        loaded.loadFromRepository()
        #expect(loaded.committed == loadedSettings)
        #expect(loaded.networkingEnabled)

        let recovery = SettingsStore(repository: InMemoryConfigRepository(loadResult: .recovery(.malformedJSON)))
        recovery.loadFromRepository()
        #expect(recovery.committed == .initial)
        #expect(isRecovery(recovery.loadState, problem: .malformedJSON))
        #expect(recovery.recoveryProblem == .malformedJSON)
        #expect(!recovery.networkingEnabled)
    }

    /// Confirms live appearance preview follows the draft and Cancel restores committed appearance.
    @Test func testDraftBeginCancelAndAppearancePreview() {
        var settings = AppSettings.initial
        settings.appearance.colorScheme = .dark
        let store = SettingsStore(repository: InMemoryConfigRepository(loadResult: .loaded(settings)))
        store.loadFromRepository()
        store.beginDraft()
        store.updateDraft { $0.appearance.colorScheme = .light }
        #expect(store.appearancePreview.colorScheme == .light)
        #expect(store.committed.appearance.colorScheme == .dark)
        store.cancelDraft()
        #expect(store.draft == nil)
        #expect(store.appearancePreview.colorScheme == .dark)
    }

    /// Ensures invalid settings drafts are rejected before repository save and preserve field issues.
    @Test func testCommitBlockedByWholeDraftValidation() async {
        let repository = InMemoryConfigRepository(loadResult: .absent)
        let store = SettingsStore(repository: repository)
        store.beginDraft()
        store.updateDraft { $0.appearance.uiSize = 99 }
        let issues = store.issues
        #expect(!issues.isEmpty)
        do {
            _ = try await store.commit(chatSelections: [], deletionChoices: [:])
            Issue.record("Invalid settings draft unexpectedly saved")
        } catch let error as SettingsStoreError {
            if case .invalidDraft(let savedIssues) = error { #expect(savedIssues == issues) }
            else { Issue.record("Unexpected settings error: \(error)") }
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }
        #expect(repository.saveCount == 0)
        #expect(store.draft != nil)
    }

    /// Tests required replacement/disconnect decisions and allows unused provider deletion without a choice.
    @Test func testProviderDeletionChoicesAreExplicitOnlyWhenReferenced() async throws {
        let deleted = provider()
        let replacement = provider(model: "other-model")
        var oldSettings = AppSettings.initial
        oldSettings.providers = [deleted]
        let repository = InMemoryConfigRepository(loadResult: .loaded(oldSettings))
        let store = SettingsStore(repository: repository)
        store.loadFromRepository()
        store.beginDraft()
        store.updateDraft { $0.providers = [replacement] }
        do {
            _ = try await store.commit(chatSelections: [(deleted.id, "synthetic-model")], deletionChoices: [:])
            Issue.record("An in-use deleted provider was accepted without a decision")
        } catch let error as SettingsStoreError {
            #expect(error == .deletionChoiceRequired(deleted.id))
        }
        let replacementResult = try await store.commit(
            chatSelections: [(deleted.id, "synthetic-model")],
            deletionChoices: [deleted.id: .replacedBy(replacement.id)]
        )
        #expect(replacementResult.saved == store.committed)
        #expect(replacementResult.deletedProviderIDs == [deleted.id])

        let secondDeleted = provider()
        var secondOld = AppSettings.initial
        secondOld.providers = [secondDeleted]
        let secondRepository = InMemoryConfigRepository(loadResult: .loaded(secondOld))
        let secondStore = SettingsStore(repository: secondRepository)
        secondStore.loadFromRepository()
        secondStore.beginDraft()
        secondStore.updateDraft { $0.providers = [] }
        let disconnectedResult = try await secondStore.commit(
            chatSelections: [(secondDeleted.id, "synthetic-model")],
            deletionChoices: [secondDeleted.id: .disconnected]
        )
        #expect(disconnectedResult.deletedProviderIDs == [secondDeleted.id])

        let unused = provider()
        var thirdOld = AppSettings.initial
        thirdOld.providers = [unused]
        let thirdRepository = InMemoryConfigRepository(loadResult: .loaded(thirdOld))
        let thirdStore = SettingsStore(repository: thirdRepository)
        thirdStore.loadFromRepository()
        thirdStore.beginDraft()
        thirdStore.updateDraft { $0.providers = [] }
        let unusedResult = try await thirdStore.commit(chatSelections: [], deletionChoices: [:])
        #expect(unusedResult.deletedProviderIDs == [unused.id])
    }

    /// Confirms a failed repository save retains both the last good committed settings and correction draft.
    @Test func testSaveFailureRetainsCommittedAndDraft() async {
        let originalProvider = provider()
        var original = AppSettings.initial
        original.providers = [originalProvider]
        let repository = InMemoryConfigRepository(loadResult: .loaded(original))
        let store = SettingsStore(repository: repository)
        store.loadFromRepository()
        store.beginDraft()
        let changedProvider = provider(model: "changed-model")
        store.updateDraft { $0.providers = [changedProvider] }
        repository.failSaves = true
        do {
            _ = try await store.commit(chatSelections: [], deletionChoices: [:])
            Issue.record("Injected settings save failure unexpectedly succeeded")
        } catch let error as ConfigSaveError {
            #expect(error == .writeFailed)
            #expect(store.committed == original)
            #expect(store.draft?.providers.first?.id == changedProvider.id)
            #expect(store.loadState.isLoaded)
        } catch {
            Issue.record("Unexpected settings commit error: \(error)")
        }
    }

    /// Keeps corrupt settings protected from normal Save until the file is repaired externally.
    @Test func testRecoveryPreventsOrdinarySave() async throws {
        let repository = InMemoryConfigRepository(loadResult: .recovery(.unknownSchemaVersion(9)))
        let store = SettingsStore(repository: repository)
        store.loadFromRepository()
        #expect(!store.networkingEnabled)
        store.beginDraft()
        do {
            _ = try await store.commit(chatSelections: [], deletionChoices: [:])
            Issue.record("Normal Save was permitted while settings were in recovery mode")
        } catch let error as SettingsStoreError {
            #expect(error == .recoveryRepairRequired)
        }
        #expect(repository.saveCount == 0)
        #expect(!store.networkingEnabled)

    }
}

/// In-memory Sendable repository fake that records saves and can inject an atomic-save failure.
private final class InMemoryConfigRepository: ConfigRepository, @unchecked Sendable {
    private let lock = NSLock()
    private var result: ConfigLoadState
    private var saveCalls = 0
    private var resetCalls = 0
    private var shouldFailSaves = false

    /// Initializes the fake with the chosen read-only load result.
    init(loadResult: ConfigLoadState) { result = loadResult }

    /// Controls whether explicit save/reset operations throw a synthetic write error.
    var failSaves: Bool {
        get { lock.withLock { shouldFailSaves } }
        set { lock.withLock { shouldFailSaves = newValue } }
    }

    /// Number of attempted ordinary saves.
    var saveCount: Int { lock.withLock { saveCalls } }

    /// Number of successful reset requests.
    var resetCount: Int { lock.withLock { resetCalls } }

    /// Returns the configured launch result without modifying fake state.
    func load() -> ConfigLoadState { lock.withLock { result } }

    /// Records a save and updates the fake only when no failure is injected.
    func save(_ settings: AppSettings) async throws {
        try lock.withLock {
            saveCalls += 1
            if shouldFailSaves { throw ConfigSaveError.writeFailed }
            result = .loaded(settings)
        }
    }

    /// Records a reset and switches the fake to defaults after a successful write.
    func resetToDefaults() async throws {
        try lock.withLock {
            if shouldFailSaves { throw ConfigSaveError.writeFailed }
            resetCalls += 1
            result = .loaded(.initial)
        }
    }

    /// Does nothing because the fake has no disk directory or stale files.
    func cleanStaleTempFiles() {}
}

/// Pattern helper for the loaded state assertion in the injected-save failure test.
private extension ConfigLoadState {
    var isLoaded: Bool { if case .loaded = self { true } else { false } }
}
