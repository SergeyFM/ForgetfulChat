// ComposerLayoutSettingsTests.swift — divider persistence, draft isolation and explicit visible variation instructions.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Checks settings-only layout writes without filesystem access, GUI actions or provider traffic.
@MainActor
struct ComposerLayoutSettingsTests {
    /// Reflow moves the divider under a stationary window-space pointer without feeding that movement back into the next drag delta.
    @Test func dragUsesStableWindowCoordinatesAcrossReflow() throws {
        var changes: [Double] = []
        var commits: [Double] = []
        let divider = NativeComposerDividerView(preferredHeight: 110, availableHeight: 900,
            onHeightChange: { changes.append($0) }, onCommit: { commits.append($0) })
        /// Creates synthetic mouse events without moving the real pointer or opening a window.
        func event(_ type: NSEvent.EventType, y: Double) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 10, y: y),
                modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1))
        }
        divider.mouseDown(with: try event(.leftMouseDown, y: 300))
        divider.mouseDragged(with: try event(.leftMouseDragged, y: 320))
        #expect(changes == [130])
        divider.frame.origin.y += 20
        divider.update(preferredHeight: 130, availableHeight: 900,
            onHeightChange: { changes.append($0) }, onCommit: { commits.append($0) })
        divider.mouseDragged(with: try event(.leftMouseDragged, y: 320))
        divider.mouseDragged(with: try event(.leftMouseDragged, y: 335))
        divider.mouseDragged(with: try event(.leftMouseDragged, y: 305))
        divider.mouseUp(with: try event(.leftMouseUp, y: 305))
        #expect(changes == [130, 130, 145, 115])
        #expect(commits == [115])
    }

    /// Chat image submissions save only the selected profile, preserve unrelated parameters and leave committed state untouched on failure.
    @Test func imageDefaultsPersistAtomicallyAndRespectDraftIsolation() async throws {
        let repository = ComposerLayoutRepository()
        let store = SettingsStore(repository: repository)
        store.loadFromRepository()
        let before = store.current
        try await store.persistImageGenerationValue(4.5, guidance: true, providerID: LocalProviderPresets.imageID)
        #expect(store.current.imageProvider?.guidanceValue == 4.5)
        #expect(store.current.additionalImageProviders == before.additionalImageProviders)
        #expect(await repository.log.saved.count == 1)
        store.beginDraft()
        await #expect(throws: SettingsStoreError.self) {
            try await store.persistImageGenerationValue(20, guidance: false, providerID: LocalProviderPresets.imageID)
        }
        store.cancelDraft()
        let failing = SettingsStore(repository: ComposerLayoutRepository(failWrites: true))
        failing.loadFromRepository()
        let initial = failing.current
        await #expect(throws: ComposerLayoutFixtureError.self) {
            try await failing.persistImageGenerationValue(4, guidance: true, providerID: LocalProviderPresets.imageID)
        }
        #expect(failing.current == initial)
    }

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
