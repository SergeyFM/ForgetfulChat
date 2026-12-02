// ThinkingControlsTests.swift — wire, persistence and migration contracts for the shared thinking controls.
import Foundation
import Testing
import AVFoundation
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Verifies observable request bodies and settings transactions using synthetic providers only.
@MainActor
struct ThinkingControlsTests {
    /// Builds a valid synthetic provider with one selected model.
    private func provider(_ model: String = "synthetic") -> ProviderConfig {
        var value = ProviderConfig(name: "Synthetic", baseURL: "https://synthetic.invalid/v1")
        value.models = [ModelEntry(id: model, chat: .supported)]
        value.selectedModelID = model
        return value
    }

    /// Serializes a provider without network access and returns the decoded request body.
    private func body(_ provider: ProviderConfig) throws -> [String: JSONValue] {
        var settings = AppSettings.initial
        settings.providers = [provider]
        var chat = Chat(id: UUID(), title: "Synthetic", manuallyNamed: false, providerID: nil, modelID: nil, messages: [], draft: ComposerState(text: "", attachments: [], rejections: []))
        chat.providerID = provider.id
        chat.modelID = provider.selectedModelID
        return try RequestBuilder().buildChatRequest(chat: chat, provider: provider, settings: settings).body
    }

    /// Persists both checkbox states across repository reload and applies the saved value to every new chat.
    @Test func speakThoughtsSurvivesChatsAndReload() async throws {
        let repository = ThinkingRepository(settings: .initial)
        let store = SettingsStore(repository: repository)
        store.loadFromRepository()
        for enabled in [true, false] {
            try await store.persistSpeakThoughts(enabled)
            let shell = AppShellModel(repository: repository, pasteboardOwner: nil)
            defer { shell.endSessionOnce() }
            for _ in 0..<2 {
                let id = shell.newChat()
                #expect(shell.audioController.voiceModeThoughtVoicingEnabled(chatID: id) == enabled)
            }
        }
        let old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(AppSettings.initial)) as! [String: Any]
        var legacy = old
        legacy.removeValue(forKey: "speakThoughts")
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: legacy)).speakThoughts == false)
    }

    /// Defaults to temperature 1, honors model overrides and keeps explicit parameter omission available.
    @Test func temperatureDefaultAndOverrides() throws {
        var value = provider()
        #expect(try body(value)["temperature"] == .number(1))
        value.parameters.temperature = nil
        #expect(try body(value)["temperature"] == .number(1))
        value.parameters.temperature = 0.7
        value.modelOverrides["synthetic"] = ModelOverride(temperature: 0.3)
        #expect(try body(value)["temperature"] == .number(0.3))
        value.modelOverrides["synthetic"]?.omittedParameterNames = ["temperature"]
        #expect(try body(value)["temperature"] == nil)
    }

    /// Off maps to none for effort and false for switch APIs; unrelated nested settings survive.
    @Test func adaptersOverrideConflictsAndPreserveTemplateFields() throws {
        var value = provider()
        value.parameters.extraJSON = #"{"reasoning_effort":"high","enable_thinking":true,"chat_template_kwargs":{"enable_thinking":true,"other":42}}"#
        value.parameters.thinking = ThinkingSettings(format: .reasoningEffort, levels: [.off, .high], level: .off)
        var result = try body(value)
        #expect(result["reasoning_effort"] == .string("none"))
        #expect(result["enable_thinking"] == nil)
        #expect(result["chat_template_kwargs"] == .object(["other": .number(42)]))
        for format in [ThinkingFormat.chatTemplate, .enableThinking] {
            value.parameters.thinking = ThinkingSettings(format: format, levels: [.off, .on], level: .off)
            result = try body(value)
            #expect(result["reasoning_effort"] == nil)
            if format == .chatTemplate {
                #expect(result["chat_template_kwargs"] == .object(["other": .number(42), "enable_thinking": .bool(false)]))
            } else { #expect(result["enable_thinking"] == .bool(false)) }
        }
    }

    /// Unknown models offer no guessed capability; a model declaration overrides the provider and rejects unavailable defaults.
    @Test func capabilityResolutionAndInvalidChoices() throws {
        var value = provider()
        #expect(value.thinkingSettings(modelID: "synthetic").levels.isEmpty)
        #expect(value.thinkingSettings(modelID: "Qwen3.8-27B").levels.isEmpty)
        #expect(!value.thinkingSettings(modelID: "gpt-5").levels.contains(.off))
        #expect(value.thinkingSettings(modelID: "gpt-5.1").levels.isEmpty)
        #expect(value.thinkingSettings(modelID: "Qwen3-Thinking-2507").levels.isEmpty)
        value.parameters.thinking = ThinkingSettings(format: .reasoningEffort, levels: [.low, .high], level: .high)
        var override = ModelOverride()
        override.thinking = ThinkingSettings(format: .chatTemplate, levels: [.off, .on], level: .off)
        value.modelOverrides["synthetic"] = override
        #expect(try body(value)["chat_template_kwargs"] == .object(["enable_thinking": .bool(false)]))
        value.modelOverrides["synthetic"]?.thinking?.level = .low
        #expect(throws: (any Error).self) { try body(value) }
        value.modelOverrides["synthetic"]?.thinking = ThinkingSettings(format: .reasoningEffort, levels: [.high, .high])
        #expect(!ConfigValidator.validateProvider(value).isEmpty)
    }

    /// Picker writes survive repository reload while active snapshots stay immutable and draft writes are refused.
    @Test func pickerPersistenceAndCapturedRequests() async throws {
        var value = provider("Qwen3.8-27B")
        value.parameters.thinking = ThinkingSettings(format: .chatTemplate, levels: [.off, .on], level: .on)
        var settings = AppSettings.initial
        settings.providers = [value]
        let repository = ThinkingRepository(settings: settings)
        let store = SettingsStore(repository: repository)
        store.loadFromRepository()
        let captured = try body(store.committed.providers[0])
        try await store.persistThinkingLevel(.off, providerID: value.id, modelID: "Qwen3.8-27B")
        #expect(store.committed.providers[0].thinkingSettings(modelID: "Qwen3.8-27B").level == .off)
        #expect(captured["chat_template_kwargs"] == .object(["enable_thinking": .bool(true)]))
        let reloaded = SettingsStore(repository: repository)
        reloaded.loadFromRepository()
        #expect(reloaded.committed == store.committed)
        store.beginDraft()
        await #expect(throws: (any Error).self) { try await store.persistThinkingLevel(.on, providerID: value.id, modelID: "Qwen3.8-27B") }
        store.cancelDraft()
        await #expect(throws: (any Error).self) { try await store.persistThinkingLevel(.high, providerID: value.id, modelID: "Qwen3.8-27B") }
        #expect(repository.saveCount == 1)
    }

    /// Settings can open during a held picker save; unrelated draft edits survive and failed saves retain the old default.
    @Test func pickerSaveRaceAndFailure() async throws {
        for fails in [false, true] {
            var settings = AppSettings.initial
            var value = provider("Qwen3.8-27B")
            value.models[0].reportedThinking = ThinkingSettings(format: .chatTemplate, levels: [.off, .on], defaultLevel: .on)
            settings.providers = [value]
            let gate = ThinkingWriteGate(fails: fails)
            let repository = ThinkingRepository(settings: settings, gate: gate)
            let store = SettingsStore(repository: repository)
            store.loadFromRepository()
            let save = Task { try await store.persistThinkingLevel(.off, providerID: value.id, modelID: "Qwen3.8-27B") }
            for _ in 0..<200 {
                if await gate.waiting { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            #expect(await gate.waiting)
            store.beginDraft()
            #expect(store.draft != nil)
            store.updateDraft { $0.providers[0].name = "Unrelated draft edit" }
            await gate.release()
            let outcome = await save.result
            #expect(store.draftSettings.providers[0].name == "Unrelated draft edit")
            if fails {
                if case .success = outcome { Issue.record("Expected write refusal") }
                #expect(store.committed == settings)
                #expect(store.draftSettings.providers[0].thinkingSettings(modelID: "Qwen3.8-27B").level == nil)
            } else {
                try outcome.get()
                #expect(store.committed.providers[0].name == value.name)
                #expect(store.draftSettings.providers[0].thinkingSettings(modelID: "Qwen3.8-27B").level == .off)
            }
            store.cancelDraft()
        }
    }

    /// Older audio settings acquire the longer delay; invalid values fail validation and sample-based endpointing follows the selected delay.
    @Test func silenceDelayMigrationAndSampleBoundaries() throws {
        var profile = AudioProviderConfig(kind: .stt)
        profile.baseURL = "https://synthetic.invalid/v1"
        profile.modelID = "synthetic"
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(profile)) as? [String: Any])
        object.removeValue(forKey: "voiceSilenceSeconds")
        let migrated = try JSONDecoder().decode(AudioProviderConfig.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(migrated.voiceSilenceSeconds == 2)
        for invalid in [0.49, 10.01, Double.nan] {
            profile.voiceSilenceSeconds = invalid
            #expect(!profile.validationIssues.isEmpty)
        }
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 8_000, channels: 1))
        for delay in [2.0, 4.0] {
            let capture = AudioCaptureBuffer(sampleRate: 8_000, channels: 1, maximumDuration: 10, silenceSeconds: delay)
            let voiced = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1))
            voiced.frameLength = 1
            voiced.floatChannelData![0][0] = 0.2
            #expect(!capture.append(voiced, endpointSilence: true))
            let frames = AVAudioFrameCount(8_000 * delay - 1)
            let quiet = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
            quiet.frameLength = frames
            quiet.floatChannelData![0].initialize(repeating: 0, count: Int(frames))
            #expect(!capture.append(quiet, endpointSilence: true))
            voiced.floatChannelData![0][0] = 0
            #expect(capture.append(voiced, endpointSilence: true))
            capture.discard()
        }
    }
}

/// Stores synthetic settings in RAM and counts explicit writes for picker persistence tests.
private final class ThinkingRepository: ConfigRepository, @unchecked Sendable {
    private var settings: AppSettings
    private(set) var saveCount = 0
    private let gate: ThinkingWriteGate?
    /// Seeds a repository without touching disk or provider services.
    init(settings: AppSettings, gate: ThinkingWriteGate? = nil) { self.settings = settings; self.gate = gate }
    /// Supplies the last synthetic settings snapshot.
    func load() -> ConfigLoadState { .loaded(settings) }
    /// Captures one explicit atomic settings write.
    func save(_ value: AppSettings) async throws { try await gate?.wait(); settings = value; saveCount += 1 }
    /// Restores empty synthetic settings when explicitly requested.
    func resetToDefaults() async throws { settings = .initial }
    /// This RAM repository creates no temporary files to clean.
    func cleanStaleTempFiles() {}
}

/// Controls a single settings-write boundary without wall-clock or filesystem dependencies.
private actor ThinkingWriteGate {
    private let fails: Bool
    private var continuation: CheckedContinuation<Void, Never>?
    private(set) var waiting = false
    /// Chooses whether the released write succeeds or refuses the value.
    init(fails: Bool) { self.fails = fails }
    /// Holds one write until released, then optionally raises a synthetic failure.
    func wait() async throws {
        waiting = true
        await withCheckedContinuation { continuation = $0 }
        waiting = false
        if fails { throw ConfigSaveError.writeFailed }
    }
    /// Releases the owned waiter once.
    func release() { let pending = continuation; continuation = nil; pending?.resume() }
}
