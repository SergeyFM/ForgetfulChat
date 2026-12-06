// FollowupControlsTests.swift — live image-count contracts, whole distinct batches, grouped speech and explicit voice discovery.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Uses synthetic settings and transports; no private config, provider service or physical audio is accessed.
@MainActor
struct FollowupControlsTests {
    /// The effective system prompt, advertised schema and captured validator agree despite old saved count text or later edits.
    @Test func configuredLimitOverridesStalePolicyAndIsCaptured() throws {
        var settings = LocalProviderPresets.settings
        settings.imageBatchLimit = 20
        settings.imageActionInstructions = AppSettings.defaultImageActionInstructions.replacingOccurrences(of: "99", with: "16") + "\nSynthetic custom detail."
        let original = settings.imageActionInstructions
        let engine = ControlsEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Generate 20 different synthetic pictures" }
        #expect(store.send(chatID: id) == .started)
        let handle = try #require(engine.handles.last)
        let body = String(decoding: try RequestBuilder().encode(handle.snapshot.body), as: UTF8.self)
        #expect(body.contains("from 1 through 20"))
        #expect(!body.contains("from 1 through 16"))
        #expect(body.contains("Current application image batch limit: 1–20"))
        #expect(body.contains("one ordered generate_images batch"))
        #expect(body.contains("Synthetic custom detail"))
        #expect(handle.snapshot.imageBatchLimit == 20)
        #expect(settings.imageActionInstructions == original)
        settings.imageBatchLimit = 2
        let arguments = try plan(count: 20, distinct: true)
        store.didReceiveImageToolCall(handle: handle, arguments: arguments)
        store.didFinish(handle: handle, outcome: .completed(finishReason: "tool_calls"))
        #expect(engine.handles.last?.kind == .image)
        #expect(throws: ImageActionPlanError.self) { try ImageActionPlan.parse(arguments, nativeTool: true, maximumCount: 2) }
        store.stop(chatID: id)
    }

    /// Ten distinct prompts retain one original batch clock and emit one completion after the final image, including queued work.
    @Test func tenDifferentImagesHaveOneCompletionDuration() throws {
        let engine = ControlsEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { LocalProviderPresets.settings }, engine: engine)
        var now = 100.0
        store.taskUptime = { now }
        var durations: [Double] = []
        store.onTaskCompleted = { durations.append($0) }
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Generate 10 different synthetic pictures" }
        #expect(store.send(chatID: id) == .started)
        let planner = try #require(engine.handles.last)
        store.didReceiveImageToolCall(handle: planner, arguments: try plan(count: 10, distinct: true))
        now = 105
        store.didFinish(handle: planner, outcome: .completed(finishReason: "tool_calls"))
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.bitmapData?.initialize(repeating: 0, count: bitmap.bytesPerRow * bitmap.pixelsHigh)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        for index in 0..<10 {
            let handle = try #require(engine.handles.last)
            #expect(handle.snapshot.body["prompt"] == .string("Synthetic scene \(index)"))
            #expect(durations.isEmpty)
            now += 10
            store.didFinish(handle: handle, outcome: .completedImage(png))
        }
        #expect(durations == [105])
        #expect(store.activeOperations.isEmpty)
    }

    /// Combining complete sentences reduces provider requests while preserving every source character and early Voice Mode output.
    @Test func groupedSpeechPreservesTextAndEarlyFirstSentence() async throws {
        let text = "First sentence. Second sentence. Third sentence. Fourth sentence."
        let segmenter = AudioSpeechSegmenter(speed: 1, sentencesPerChunk: 2)
        var chunks: [String] = []
        try await segmenter.append(text, source: .answer) { _, chunk in chunks.append(chunk) }
        try await segmenter.finish { _, chunk in chunks.append(chunk) }
        #expect(chunks.count == 2)
        #expect(chunks.joined() == text)
        let streaming = AudioSpeechSegmenter(speed: 1, sentencesPerChunk: 2, emitFirstSentence: true)
        var early: [String] = []
        try await streaming.append("First sentence.", source: .answer) { _, text in early.append(text) }
        #expect(early == ["First sentence."])
        try await streaming.append(" Second sentence. Third sentence.", source: .answer) { _, text in early.append(text) }
        #expect(early.count == 2)
        #expect(early.joined() == "First sentence. Second sentence. Third sentence.")
    }

    /// Older audio JSON keeps query-free voice discovery, while the opt-in survives a complete export/reload.
    @Test func modelVoiceDiscoveryMigrationAndRoundTrip() throws {
        var provider = AudioProviderConfig(kind: .tts)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(provider)) as? [String: Any])
        object.removeValue(forKey: "voicesIncludeModel")
        let legacy = try JSONDecoder().decode(AudioProviderConfig.self,
            from: JSONSerialization.data(withJSONObject: object))
        #expect(!legacy.voicesIncludeModel)
        provider.voicesIncludeModel = true
        #expect(try JSONDecoder().decode(AudioProviderConfig.self, from: JSONEncoder().encode(provider)).voicesIncludeModel)
    }

    /// Model-specific discovery encodes the exact model as one optional query value without synthesis.
    @Test func voiceDiscoveryCanScopeToSelectedModel() async throws {
        var provider = AudioProviderConfig(kind: .tts)
        provider.baseURL = "https://voices.example.invalid/v1"
        provider.modelID = "model + /?&=日本語"
        provider.voicesIncludeModel = true
        let transport = ScriptedTransport(response: .init(chunks: [.init(data: Data(#"{"voices":["model-voice"]}"#.utf8))]))
        #expect(try await AudioProviderClient(transport: transport).discoverVoices(provider: provider) == ["model-voice"])
        let request = try #require(transport.requests.first)
        let components = try #require(URLComponents(url: request.url, resolvingAgainstBaseURL: false))
        #expect(components.queryItems == [URLQueryItem(name: "model", value: provider.modelID)])
        #expect(request.body == nil)
        #expect(request.method == "GET")
    }

    /// Discovery is a GET with captured auth and no body; supported voice envelopes preserve provider order without selecting a voice.
    @Test func voicesAreExplicitBoundedAndPreserveSelectedVoice() async throws {
        var provider = AudioProviderConfig(kind: .tts)
        provider.baseURL = "https://voices.example.invalid/v1"
        provider.modelID = "synthetic"
        provider.voice = "keep-current"
        provider.auth = AuthConfig(mode: .bearer, secret: "synthetic-secret")
        let transport = ScriptedTransport(response: .init(chunks: [.init(data: Data(#"{"voices":["new-voice","keep-current","new-voice"]}"#.utf8))]))
        let budget = MemoryBudget()
        let voices = try await AudioProviderClient(transport: transport, budget: budget).discoverVoices(provider: provider)
        #expect(voices == ["new-voice", "keep-current"])
        #expect(provider.voice == "keep-current")
        let request = try #require(transport.requests.first)
        #expect(request.method == "GET")
        #expect(request.body == nil)
        #expect(request.url.path == "/v1/audio/voices")
        #expect(request.url.query == nil)
        #expect(request.headers["Authorization"] == "Bearer synthetic-secret")
        #expect(await budget.reservedBytes == 0)
        #expect(try AudioProviderClient.parseVoices(Data(#"{"data":[{"id":"F1","name":"Friendly"},{"voice_id":"M1"}]}"#.utf8)) == ["F1", "M1"])
        #expect(throws: AudioProviderError.self) { try AudioProviderClient.parseVoices(Data(#"{"voices":["ok",{}]}"#.utf8)) }
        #expect(throws: AudioProviderError.self) { try AudioProviderClient.parseVoices(Data(repeating: 32, count: 256 * 1024 + 1)) }
    }

    /// New preferences round-trip and invalid limits do not become network-usable settings.
    @Test func settingsBoundsAndLegacyDefaults() throws {
        var settings = LocalProviderPresets.settings
        settings.imageBatchLimit = 12
        #expect(try SettingsTransfer.decode(SettingsTransfer.encode(settings)) == settings)
        for count in [0, 100] {
            settings.imageBatchLimit = count
            #expect(throws: (any Error).self) { try SettingsTransfer.encode(settings) }
        }
        var profile = AudioProviderConfig(kind: .tts)
        profile.baseURL = "https://audio.example.invalid/v1"
        profile.modelID = "synthetic"
        profile.voice = "unchanged"
        let data = try JSONEncoder().encode(profile)
        let decoded = try JSONDecoder().decode(AudioProviderConfig.self, from: data)
        #expect(decoded.voice == "unchanged")
        #expect(decoded.sentencesPerChunk == 2)
        profile.sentencesPerChunk = 0
        #expect(!profile.validationIssues.isEmpty)
    }

    /// The completion tone parses as a short playable asset rather than silently becoming nil.
    @Test func completionToneHasExpectedDuration() throws {
        let duration = try #require(CompletionSound.shared.duration)
        #expect((0.09...0.11).contains(duration))
    }

    /// Encodes a complete native plan of exact-count shared or different synthetic prompts.
    private func plan(count: Int, distinct: Bool) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: ["mode": distinct ? "different_scenes" : "same_scene",
            "images": (0..<count).map { ["prompt": distinct ? "Synthetic scene \($0)" : "Synthetic scene"] }]), as: UTF8.self)
    }
}

/// Captures admitted handles without I/O so tests can complete an entire image chain on a controlled clock.
@MainActor private final class ControlsEngine: OperationEngine {
    var handles: [OperationHandle] = []
    /// Captures the immutable request and lets the test drive the observer explicitly.
    func start(handle: OperationHandle, observer: any OperationObserver) { handles.append(handle) }
    /// Has no transport or asynchronous cancellation resources.
    func cancel(chatID: UUID) {}
}
