// SettingsFollowupTests.swift — synthetic settings interchange, explicit thought speech and completion lifecycle checks.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Verifies complete replacement and RAM-only interaction policies without using personal settings or providers.
@MainActor
struct SettingsFollowupTests {
    /// Every collection, credential and preference round-trips; missing legacy sound keys receive valid defaults.
    @Test func completeSettingsRoundTripAndLegacySoundDefaults() throws {
        var settings = LocalProviderPresets.settings
        settings.providers[0].auth = AuthConfig(mode: .bearer, secret: "synthetic-export-secret")
        settings.audioProviders = [AudioProviderKind.tts, .stt].map { kind in
            var provider = AudioProviderConfig(kind: kind)
            provider.baseURL = "https://audio.example.invalid/v1"
            provider.modelID = "synthetic-model"
            return provider
        }
        settings.completionBeepEnabled = false
        settings.completionBeepAfterSeconds = 123
        let data = try SettingsTransfer.encode(settings)
        #expect(try SettingsTransfer.decode(data) == settings)
        var legacy = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "completionBeepEnabled")
        legacy.removeValue(forKey: "completionBeepAfterSeconds")
        let decoded = try SettingsTransfer.decode(JSONSerialization.data(withJSONObject: legacy))
        #expect(decoded.completionBeepEnabled)
        #expect(decoded.completionBeepAfterSeconds == 60)
        for threshold in [0, -1, 86401] {
            settings.completionBeepAfterSeconds = threshold
            #expect(throws: (any Error).self) { try SettingsTransfer.encode(settings) }
        }
    }

    /// Invalid imports preserve both committed data and an existing draft; Cancel and Save retain their transaction meanings.
    @Test func importReplacesWholeDraftAndSurvivesRestart() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = FileConfigRepository(supportDirectory: directory)
        try await repository.save(LocalProviderPresets.settings)
        let store = SettingsStore(repository: repository, includeLocalProviders: true)
        store.loadFromRepository()
        store.beginDraft()
        store.updateDraft { $0.globalSystemPrompt = "Synthetic unsaved prompt" }
        let previous = store.draft
        #expect(throws: (any Error).self) { try store.importDraft(Data("{}".utf8)) }
        #expect(store.draft == previous)
        try store.importDraft(SettingsTransfer.encode(.initial))
        #expect(store.draftSettings == .initial)
        #expect(store.current == LocalProviderPresets.settings)
        store.cancelDraft()
        #expect(store.draftSettings == LocalProviderPresets.settings)
        try store.importDraft(SettingsTransfer.encode(.initial))
        _ = try await store.commit(chatSelections: [], deletionChoices: [:])
        store.loadFromRepository()
        #expect(store.current == .initial)
        #expect(store.current.providers.isEmpty)
        #expect(store.current.allImageProviders.isEmpty)
    }

    /// File export is private and bounded, and imports reject links, nonregular inputs and malformed references.
    @Test func transferFilesUsePrivateRegularFiles() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("settings.json")
        try SettingsTransfer.write(.initial, to: file)
        #expect(try SettingsTransfer.read(from: file) == .initial)
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        let link = directory.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        #expect(throws: (any Error).self) { try SettingsTransfer.read(from: link) }
        #expect(throws: (any Error).self) { try SettingsTransfer.write(.initial, to: link) }
        #expect(throws: (any Error).self) { try SettingsTransfer.read(from: directory) }
        var invalid = AppSettings.initial
        invalid.defaultChatProviderID = UUID()
        #expect(throws: (any Error).self) { try SettingsTransfer.decode(JSONEncoder().encode(invalid)) }
        #expect(throws: (any Error).self) {
            try SettingsTransfer.decode(Data(repeating: 32, count: Limits.settingsFileMaxBytes + 1))
        }
    }

    /// A thought region's native Speak action bypasses whole-answer policy and selected text stays exact.
    @Test func thoughtContextSpeakTargetsThoughts() throws {
        var spoken: [String] = []
        var wholeAnswerCount = 0
        var actions = SelectedTextActions(copy: { _ in }, save: { _ in }, generateImage: { _ in })
        actions.contextText = "Synthetic answer"
        actions.speak = { spoken.append($0) }
        actions.speakContext = { wholeAnswerCount += 1 }
        let view = ActionTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 80))
        view.string = "Synthetic thoughts"
        view.isEditable = false
        view.textActions = actions.targetingThoughtSpeech(view.string)
        let event = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero,
            modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        let menu = try #require(view.menu(for: event))
        let item = try #require(menu.items.first { $0.title == "Speak" })
        #expect(item.isEnabled)
        _ = view.perform(try #require(item.action), with: item)
        #expect(spoken == ["Synthetic thoughts"])
        #expect(wholeAnswerCount == 0)
        view.setSelectedRange(NSRange(location: 10, length: 8))
        _ = view.perform(try #require(item.action), with: item)
        #expect(spoken == ["Synthetic thoughts", "thoughts"])
        #expect(wholeAnswerCount == 0)
    }

    /// Planning and serial images form one timed task and emit one completion event after the final image.
    @Test func completionWaitsForEntireImageBatch() throws {
        let engine = FollowupEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { LocalProviderPresets.settings }, engine: engine)
        var now = 100.0
        store.taskUptime = { now }
        var durations: [Double] = []
        store.onTaskCompleted = { durations.append($0) }
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Generate two synthetic pictures" }
        #expect(store.send(chatID: id) == .started)
        let planner = try #require(engine.handles.last)
        store.didReceiveImageToolCall(handle: planner,
            arguments: #"{"mode":"same_scene","images":[{"prompt":"Synthetic blue square"},{"prompt":"Synthetic blue square"}]}"#)
        now = 120
        store.didFinish(handle: planner, outcome: .completed(finishReason: "tool_calls"))
        #expect(durations.isEmpty)
        let first = try #require(engine.handles.last)
        #expect(first.kind == .image)
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let data = try #require(bitmap.representation(using: .png, properties: [:]))
        now = 141
        store.didFinish(handle: first, outcome: .completedImage(data))
        #expect(durations.isEmpty)
        let second = try #require(engine.handles.last)
        #expect(second.opToken != first.opToken)
        now = 162
        store.didFinish(handle: second, outcome: .completedImage(data))
        #expect(durations == [62])
    }

    /// Success notifies once before queued work starts; canceled, failed and stale callbacks never notify.
    @Test func completionIgnoresStopFailureAndStaleCallbacks() throws {
        let engine = FollowupEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { LocalProviderPresets.settings }, engine: engine)
        var now = 100.0
        store.taskUptime = { now }
        var durations: [Double] = []
        store.onTaskCompleted = { durations.append($0) }
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Synthetic first task" }
        #expect(store.send(chatID: id) == .started)
        let first = try #require(engine.handles.last)
        store.updateDraft(chatID: id) { $0.text = "Synthetic queued task" }
        #expect(store.send(chatID: id) == .queued)
        now = 161
        store.didFinish(handle: first, outcome: .completed(finishReason: "stop"))
        #expect(durations == [61])
        store.didFinish(handle: first, outcome: .completed(finishReason: "stop"))
        #expect(durations == [61])
        let second = try #require(engine.handles.last)
        store.stop(chatID: id)
        store.didFinish(handle: second, outcome: .completed(finishReason: "stop"))
        #expect(durations == [61])
        store.updateDraft(chatID: id) { $0.text = "Synthetic failed task" }
        #expect(store.send(chatID: id) == .started)
        store.didFinish(handle: try #require(engine.handles.last), outcome: .failed(ErrorNotice(message: "Synthetic error", kind: .transport("synthetic"))))
        #expect(durations == [61])
    }
}

/// Retains synthetic handles for deterministic terminal delivery without a transport.
@MainActor
private final class FollowupEngine: OperationEngine {
    var handles: [OperationHandle] = []
    /// Captures one admitted handle without starting I/O.
    func start(handle: OperationHandle, observer: any OperationObserver) { handles.append(handle) }
    /// Cancellation needs no asynchronous acknowledgement for this no-I/O fixture.
    func cancel(chatID: UUID) {}
}
