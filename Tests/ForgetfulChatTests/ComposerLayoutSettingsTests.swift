// ComposerLayoutSettingsTests.swift — divider persistence, draft isolation and explicit visible variation instructions.
import Foundation
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Checks settings-only layout writes without filesystem access, GUI actions or provider traffic.
@MainActor
struct ComposerLayoutSettingsTests {
    /// Existing settings load defaults for both additions and round-trip future layout/instruction edits.
    @Test func legacySettingsDecodeAndValidateNewPreferences() throws {
        let initial = LocalProviderPresets.settings
        let encoded = try JSONEncoder().encode(initial)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "composerHeight")
        object.removeValue(forKey: "imageVariationInstructions")
        let legacy = try JSONSerialization.data(withJSONObject: object)
        var restored = try JSONDecoder().decode(AppSettings.self, from: legacy)
        #expect(restored.composerHeight == 110)
        #expect(restored.imageVariationInstructions == AppSettings.defaultImageVariationInstructions)
        restored.composerHeight = 240
        restored.imageVariationInstructions = "Visible scene instructions."
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(restored)) == restored)
        for invalid in [Double.nan, .infinity, 53, 601] {
            restored.composerHeight = invalid
            #expect(ConfigValidator.validateSettings(restored).contains("Input height must be between 54 and 600 points."))
        }
        restored.composerHeight = 240
        restored.imageVariationInstructions = String(repeating: "x", count: 64 * 1024 + 1)
        #expect(ConfigValidator.validateSettings(restored).contains("Different-scene image instructions must not exceed 64 KiB."))
    }

    /// A divider gesture during Settings edits stages layout without writing any settings.
    @Test func dividerSaveDoesNotCommitUnrelatedDraft() async throws {
        let repository = ComposerLayoutRepository()
        let store = SettingsStore(repository: repository)
        store.loadFromRepository()
        store.beginDraft()
        store.updateDraft {
            $0.providers[0].name = "Unsaved provider rename"
            $0.globalSystemPrompt = "Unsaved global instruction"
        }
        try await store.persistComposerHeight(230)
        let saved = await repository.log.saved
        #expect(saved.isEmpty)
        #expect(store.current.composerHeight == 110)
        #expect(store.draftSettings.providers[0].name == "Unsaved provider rename")
        #expect(store.draftSettings.globalSystemPrompt == "Unsaved global instruction")
        #expect(store.draftSettings.composerHeight == 230)
        store.cancelDraft()
        #expect(store.current.composerHeight == 110)
        #expect(store.draftSettings.globalSystemPrompt.isEmpty)
        try await store.persistComposerHeight(230)
        #expect(await repository.log.saved.count == 1)
    }

    /// Staged layout edits never reach even a failing repository until Save is pressed.
    @Test func stagedDividerDoesNotWrite() async throws {
        let repository = ComposerLayoutRepository(failWrites: true)
        let store = SettingsStore(repository: repository)
        store.loadFromRepository()
        store.beginDraft()
        store.updateDraft { $0.imageVariationInstructions = "Keep this draft instruction." }
        try await store.persistComposerHeight(240)
        #expect(store.current.composerHeight == 110)
        #expect(store.draftSettings.composerHeight == 240)
        #expect(store.draftSettings.imageVariationInstructions == "Keep this draft instruction.")
        #expect(await repository.log.saved.isEmpty)
    }

    /// A gesture arriving during Save waits for its new committed settings instead of overwriting them with stale values.
    @Test func dividerSaveSerializesAfterExplicitSettingsCommit() async throws {
        let repository = ComposerLayoutRepository(holdFirstWrite: true)
        let store = SettingsStore(repository: repository)
        store.loadFromRepository()
        store.beginDraft()
        store.updateDraft { $0.globalSystemPrompt = "Explicitly saved global instruction." }
        let commit = Task { try await store.commit(chatSelections: [], deletionChoices: [:]) }
        for _ in 0..<200 {
            if await repository.log.waiting { break }
            await Task.yield()
        }
        #expect(await repository.log.waiting)
        let layout = Task { try await store.persistComposerHeight(260) }
        await Task.yield()
        await repository.log.release()
        _ = try await commit.value
        try await layout.value
        #expect(store.current.composerHeight == 260)
        #expect(store.current.globalSystemPrompt == "Explicitly saved global instruction.")
        let saved = await repository.log.saved
        #expect(saved.count == 2)
        #expect(saved.last?.composerHeight == 260)
        #expect(saved.last?.globalSystemPrompt == "Explicitly saved global instruction.")
    }

    /// Provider edits made while the layout-only save awaits disk remain editable and do not leak into that save.
    @Test func draftEditsRemainAvailableDuringLayoutSave() async throws {
        let repository = ComposerLayoutRepository(holdFirstWrite: true)
        let store = SettingsStore(repository: repository)
        store.loadFromRepository()
        let layout = Task { try await store.persistComposerHeight(250) }
        for _ in 0..<200 {
            if await repository.log.waiting { break }
            await Task.yield()
        }
        #expect(await repository.log.waiting)
        store.beginDraft()
        store.updateDraft { $0.globalSystemPrompt = "Typed during layout save." }
        await repository.log.release()
        try await layout.value
        #expect(store.draftSettings.globalSystemPrompt == "Typed during layout save.")
        #expect(store.draftSettings.composerHeight == 250)
        #expect(store.current.globalSystemPrompt.isEmpty)
        #expect(await repository.log.saved.last?.globalSystemPrompt == "")
    }

    /// Resizing cannot consume the entire viewport or persist non-finite/out-of-range values.
    @Test func visibleInputHeightRemainsBoundedByWindow() {
        #expect(composerHeightForViewport(500, availableHeight: 400) == 140)
        #expect(composerHeightForViewport(300, availableHeight: 900) == 300)
        #expect(composerHeightForViewport(900, availableHeight: 1000) == 600)
        #expect(composerHeightForViewport(.nan, availableHeight: 800) == 110)
        #expect(composerHeightForViewport(0, availableHeight: 800) == 54)
    }
}

/// Isolated repository whose asynchronous recorder can hold or reject a settings-only save.
private final class ComposerLayoutRepository: ConfigRepository, @unchecked Sendable {
    let log: ComposerLayoutSaveLog
    /// Configures deterministic write behavior without accessing host settings.
    init(failWrites: Bool = false, holdFirstWrite: Bool = false) {
        log = ComposerLayoutSaveLog(failWrites: failWrites, holdFirstWrite: holdFirstWrite)
    }
    /// Supplies valid credential-free defaults.
    func load() -> ConfigLoadState { .loaded(LocalProviderPresets.settings) }
    /// Records only the value explicitly handed to the persistence seam.
    func save(_ settings: AppSettings) async throws { try await log.save(settings) }
    /// No filesystem exists in this fixture.
    func resetToDefaults() async throws {}
    /// Creates no temporary settings files.
    func cleanStaleTempFiles() {}
}

/// Represents the fixture's explicit refusal without embedding settings values in errors.
private enum ComposerLayoutFixtureError: Error { case refused }

/// Serializes save observations and exposes a controlled first-save suspension for race coverage.
private actor ComposerLayoutSaveLog {
    private let failWrites: Bool
    private var holdNext: Bool
    private var continuation: CheckedContinuation<Void, Never>?
    private(set) var waiting = false
    private(set) var saved: [AppSettings] = []
    /// Initializes the bounded write behavior.
    init(failWrites: Bool, holdFirstWrite: Bool) { self.failWrites = failWrites; holdNext = holdFirstWrite }
    /// Suspends only the first selected write, then records success or throws the configured refusal.
    func save(_ settings: AppSettings) async throws {
        if holdNext {
            holdNext = false
            waiting = true
            await withCheckedContinuation { continuation = $0 }
            waiting = false
        }
        if failWrites { throw ComposerLayoutFixtureError.refused }
        saved.append(settings)
    }
    /// Releases the held write exactly once.
    func release() { let savedContinuation = continuation; continuation = nil; savedContinuation?.resume() }
}
