// StatusAndSessionSettingsTests.swift — memory allowance, draft settings and content-free status lifecycle regressions.
import Foundation
import AppKit
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Uses synthetic requests and no-op storage without touching host settings or provider services.
@MainActor
struct StatusAndSessionSettingsTests {
    /// Existing configurations retain confirmation and 256 MiB defaults; custom values survive encoding.
    @Test func legacyDefaultsAndSettingsRoundTrip() throws {
        var settings = AppSettings.initial
        settings.confirmBeforeDeleting = false
        settings.sessionMemoryLimitMiB = 1024
        let encoded = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: encoded)
        #expect(!decoded.confirmBeforeDeleting)
        #expect(decoded.sessionMemoryLimitMiB == 1024)
        var legacy = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacy.removeValue(forKey: "confirmBeforeDeleting")
        legacy.removeValue(forKey: "sessionMemoryLimitMiB")
        let old = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: legacy))
        #expect(old.confirmBeforeDeleting)
        #expect(old.sessionMemoryLimitMiB == 256)
        settings.sessionMemoryLimitMiB = 0
        #expect(!ConfigValidator.validateSettings(settings).isEmpty)
    }

    /// Changed limits govern real reservations, including allocations larger than the former fixed 256 MiB.
    @Test func memoryLimitCanGrowAndShrinkWithoutLosingAccounting() async throws {
        let budget = MemoryBudget()
        budget.setLimit(bytes: 512 * 1024 * 1024)
        let reservation = try await budget.reserve(kind: .operationPeak, bytes: 300 * 1024 * 1024)
        budget.setLimit(bytes: 128 * 1024 * 1024)
        #expect(await budget.usedBytes == 300 * 1024 * 1024)
        do {
            _ = try await budget.reserve(kind: .operationPeak, bytes: 1)
            Issue.record("Growth above the lowered limit was admitted")
        } catch BudgetError.overBudget { }
        await budget.release(reservation)
        #expect(budget.replaceRetainedPayloadBytes(100 * 1024 * 1024))
        budget.setLimit(bytes: 64 * 1024 * 1024)
        #expect(budget.replaceRetainedPayloadBytes(90 * 1024 * 1024))
        #expect(!budget.replaceRetainedPayloadBytes(110 * 1024 * 1024))
        #expect(budget.replaceRetainedPayloadBytes(0))
        #expect(await budget.usedBytes == 0)
    }

    /// Draft memory/deletion preferences take effect only after a successful explicit Save.
    @Test func settingsStayPendingUntilSave() async throws {
        let budget = MemoryBudget()
        let shell = AppShellModel(repository: StatusRepository(), budget: budget,
                                  initialSettings: LocalProviderPresets.settings)
        shell.settingsStore.beginDraft()
        shell.settingsStore.updateDraft { $0.sessionMemoryLimitMiB = 512; $0.confirmBeforeDeleting = false }
        shell.refresh()
        #expect(budget.limitBytes == 256 * 1024 * 1024)
        #expect(shell.settingsStore.current.confirmBeforeDeleting)
        _ = try await shell.settingsStore.commit(chatSelections: [], deletionChoices: [:])
        shell.refresh()
        #expect(budget.limitBytes == 512 * 1024 * 1024)
        #expect(!shell.settingsStore.current.confirmBeforeDeleting)
    }

    /// Rebuilding a queued request retains its Send time rather than resetting elapsed time at execution.
    @Test func queuedElapsedIncludesWaiting() throws {
        let engine = StatusEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { LocalProviderPresets.settings }, engine: engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Blocking request" }
        #expect(store.send(chatID: id) == .started)
        let first = try #require(engine.handles.last)
        store.updateDraft(chatID: id) { $0.text = "Queued request" }
        #expect(store.send(chatID: id) == .queued)
        let submittedBy = ProcessInfo.processInfo.systemUptime
        #expect(store.queuedRequestCount(chatID: id) == 1)
        store.didFinish(handle: first, outcome: .completed(finishReason: "stop"))
        #expect(store.queuedRequestCount(chatID: id) == 0)
        #expect(try #require(store.requestStatistics[id]).startedUptime <= submittedBy)
    }

    /// Estimated tok/s uses the explicit four-character heuristic and rejects undefined conversion factors.
    @Test func estimatedTokenSpeedIsExplicitAndFrozen() throws {
        let engine = StatusEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { LocalProviderPresets.settings }, engine: engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Synthetic question" }
        #expect(store.send(chatID: id) == .started)
        var statistics = try #require(store.requestStatistics[id])
        #expect(statistics.estimatedTokensPerSecond(at: 102) == nil)
        statistics.firstOutputUptime = 100
        statistics.finishedUptime = 102
        statistics.outputCharacters = 80
        #expect(statistics.estimatedTokensPerSecond(at: 999) == 10)
        #expect(statistics.estimatedTokensPerSecond(averageCharactersPerToken: 2, at: 999) == 20)
        #expect(statistics.estimatedTokensPerSecond(averageCharactersPerToken: 0) == nil)
        #expect(statistics.estimatedTokensPerSecond(averageCharactersPerToken: .nan) == nil)
    }

    /// Native tracking areas survive value refreshes and deliver entry/exit without taking input focus.
    @Test func nativeStatusHoverTrackingIsStable() throws {
        var events: [Bool] = []
        let view = StatusHoverView { events.append($0) }
        view.frame = NSRect(x: 0, y: 0, width: 120, height: 20)
        view.updateTrackingAreas()
        let area = try #require(view.trackingAreas.first)
        for _ in 0..<20 { view.updateTrackingAreas() }
        #expect(view.trackingAreas.count == 1)
        #expect(view.trackingAreas.first === area)
        #expect(area.options.contains(.activeAlways))
        #expect(!view.acceptsFirstResponder)
        let event = try #require(NSEvent.mouseEvent(with: .mouseMoved, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
        view.mouseEntered(with: event)
        view.mouseExited(with: event)
        #expect(events == [true, false])
    }

    /// Statistics freeze on completion/Stop, reset for the next attempt and ignore stale fragments.
    @Test func statusLifecycleIsPerAttemptAndClearedOnDeletion() throws {
        let engine = StatusEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { LocalProviderPresets.settings }, engine: engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Synthetic question" }
        #expect(store.send(chatID: id) == .started)
        let first = try #require(engine.handles.last)
        store.didBeginStreaming(handle: first)
        store.didAppend(handle: first, thought: "abc", answer: "de")
        #expect(store.requestStatistics[id]?.state == "Receiving")
        #expect(store.requestStatistics[id]?.outputCharacters == 5)
        store.didFinish(handle: first, outcome: .completed(finishReason: "stop"))
        let finished = try #require(store.requestStatistics[id])
        #expect(finished.state == "Completed")
        #expect(finished.elapsed(at: 0) == finished.elapsed(at: 1_000_000))
        #expect(finished.outputLimit == 16384)
        store.updateDraft(chatID: id) { $0.text = "Second request" }
        #expect(store.send(chatID: id) == .started)
        store.didAppend(handle: first, thought: nil, answer: "stale")
        #expect(store.requestStatistics[id]?.outputCharacters == 0)
        store.stop(chatID: id)
        #expect(store.requestStatistics[id]?.state == "Stopped")
        store.deleteChat(chatID: id)
        #expect(store.requestStatistics[id] == nil)
        #expect((ProcessMemorySample.bytes() ?? 0) > 0)
    }
}

/// Stores nothing outside this synthetic test.
private struct StatusRepository: ConfigRepository {
    /// Supplies distribution defaults through the caller's injected settings.
    func load() -> ConfigLoadState { .absent }
    /// Accepts explicit synthetic saves without filesystem activity.
    func save(_ settings: AppSettings) async throws {}
    /// Implements the legacy repository operation without side effects.
    func resetToDefaults() async throws {}
    /// Owns no temporary files.
    func cleanStaleTempFiles() {}
}

/// Captures handles while tests drive observer callbacks synchronously.
@MainActor private final class StatusEngine: OperationEngine {
    var handles: [OperationHandle] = []
    /// Records a request without contacting its provider.
    func start(handle: OperationHandle, observer: any OperationObserver) { handles.append(handle) }
    /// No transport work exists to cancel.
    func cancel(chatID: UUID) {}
}
