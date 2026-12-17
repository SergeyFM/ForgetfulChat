// LocalModelMetadataTests.swift — opt-in, serialized local discovery and short real-model app requests.
// Ordinary runs skip networking. FC_RUN_LOCAL_MODEL_TESTS or FC_RUN_SPLASH opts into synthetic loopback checks.
import AVFoundation
import Foundation
import Testing
@testable import ForgetfulChat

/// Verifies reported metadata and real streaming through the production store without reading user settings.
@Suite(.serialized) @MainActor
struct LocalModelMetadataTests {
    /// Replays an independently configured synthetic candidate through production request serialization without any provider calls.
    @Test func independentCandidateOfflineWireContracts() throws {
        guard let path = ProcessInfo.processInfo.environment["FC_LUNA_OFFLINE_SETTINGS_FILE"] else { return }
        let settings = try SettingsTransfer.decode(Data(contentsOf: URL(fileURLWithPath: path)))
        var checked = 0
        for original in settings.providers {
            for model in original.models {
                let declaration = original.thinkingSettings(modelID: model.id)
                #expect(!declaration.levels.isEmpty)
                for level in declaration.levels {
                    var provider = original
                    var thinking = declaration
                    thinking.level = level
                    provider.modelOverrides[model.id]?.thinking = thinking
                    let chat = Chat(id: UUID(), title: "Synthetic candidate", manuallyNamed: false,
                        providerID: provider.id, modelID: model.id, messages: [],
                        draft: ComposerState(text: "Synthetic offline verification", attachments: [], rejections: []))
                    var effectiveSettings = settings
                    effectiveSettings.providers = [provider]
                    let body = try RequestBuilder().buildChatRequest(chat: chat, provider: provider, settings: effectiveSettings).body
                    switch thinking.format {
                    case .reasoningEffort:
                        #expect(body["reasoning_effort"] == .string(level == .off ? "none" : level.rawValue))
                    case .reasoningEffortWithSwitch:
                        #expect(body["reasoning_effort"] == (level == .off ? nil : .string(level.rawValue)))
                        #expect(body["chat_template_kwargs"] == .object(["enable_thinking": .bool(level != .off)]))
                    case .chatTemplate:
                        #expect(body["reasoning_effort"] == nil)
                        #expect(body["chat_template_kwargs"] == .object(["enable_thinking": .bool(level != .off)]))
                    default: Issue.record("Unverified candidate thinking format")
                    }
                    checked += 1
                }
            }
        }
        print("LUNA_OFFLINE_WIRE_CHOICES " + String(checked))
        #expect(checked == 28)
    }

    /// Runs each configured model through the production request path using an independently prepared, explicit synthetic settings file.
    @Test func independentlyConfiguredThinkingSettings() async throws {
        guard let path = ProcessInfo.processInfo.environment["FC_LUNA_SETTINGS_FILE"] else { return }
        let settings = try SettingsTransfer.decode(Data(contentsOf: URL(fileURLWithPath: path)))
        var records: [[String: Any]] = []
        for provider in settings.providers {
            for model in provider.models {
                let thinking = provider.thinkingSettings(modelID: model.id)
                #expect(!thinking.levels.isEmpty)
                let coordinator = RequestCoordinator(transport: EphemeralStreamTransport(), assetTransfer: nil)
                let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: coordinator)
                let chatID = store.newChat()
                store.setSelection(chatID: chatID, providerID: provider.id, modelID: model.id)
                store.updateDraft(chatID: chatID) { $0.text = "What is 13 times 17? Answer with only the integer." }
                let began = ProcessInfo.processInfo.systemUptime
                #expect(store.send(chatID: chatID) == .started)
                while store.activeOperationCount > 0 && ProcessInfo.processInfo.systemUptime - began < 130 {
                    try await Task.sleep(nanoseconds: 100_000_000)
                }
                if store.activeOperationCount > 0 { store.stop(chatID: chatID) }
                let answer = try #require(store.chats.first?.messages.last)
                let snapshot = try #require(answer.requestSnapshot)
                let level = try #require(thinking.effectiveLevel)
                switch thinking.format {
                case .reasoningEffort:
                    #expect(snapshot.body["reasoning_effort"] == .string(level == .off ? "none" : level.rawValue))
                case .reasoningEffortWithSwitch:
                    #expect(snapshot.body["reasoning_effort"] == (level == .off ? nil : .string(level.rawValue)))
                    #expect(snapshot.body["chat_template_kwargs"] == .object(["enable_thinking": .bool(level != .off)]))
                case .chatTemplate:
                    #expect(snapshot.body["chat_template_kwargs"] == .object(["enable_thinking": .bool(level != .off)]))
                default: Issue.record("Candidate uses an unverified thinking wire format")
                }
                let completed: Bool
                if case .completed = answer.state { completed = true } else { completed = false }
                #expect(completed)
                #expect(answer.answerText.trimmingCharacters(in: .whitespacesAndNewlines) == "221")
                records.append(["model": model.id, "completed": completed, "answer": answer.answerText,
                    "thought_characters": answer.thoughtText.count, "thinking_format": thinking.format.rawValue,
                    "thinking_level": level.rawValue, "wire_controls_verified": true,
                    "seconds": ProcessInfo.processInfo.systemUptime - began])
            }
        }
        for speech in settings.audioProviders where speech.kind == .tts {
            #expect(speech.voicesIncludeModel)
            let voices = try await AudioProviderClient(transport: EphemeralStreamTransport()).discoverVoices(provider: speech)
            #expect(voices == speech.availableVoices)
            if let voice = speech.voice { #expect(voices.contains(voice)) }
            records.append(["audio_model": speech.modelID, "voices_verified": voices.count, "model_scoped_get": true])
        }
        print("LUNA_APP_RESULTS " + String(decoding: try JSONSerialization.data(withJSONObject: records, options: [.sortedKeys]), as: UTF8.self))
    }

    /// Synthesizes two short synthetic clips, decodes them in memory, and transcribes one without microphone access or staging files.
    @Test func authorizedLocalSpeechRoundTrip() async throws {
        guard ProcessInfo.processInfo.environment["FC_RUN_LOCAL_SPEECH_TESTS"] == "1",
              let path = ProcessInfo.processInfo.environment["FC_LUNA_SETTINGS_FILE"] else { return }
        let settings = try SettingsTransfer.decode(Data(contentsOf: URL(fileURLWithPath: path)))
        let client = AudioProviderClient(transport: EphemeralStreamTransport())
        var firstWave: Data?
        var records: [[String: Any]] = []
        for original in settings.audioProviders where original.kind == .tts {
            var provider = original
            provider.totalTimeoutSeconds = 120
            let start = ProcessInfo.processInfo.systemUptime
            let wave = try await client.synthesize(text: "The blue butterfly is home.", provider: provider)
            #expect(wave.starts(with: Data("RIFF".utf8)))
            let decoded = try AVAudioPlayer(data: wave)
            #expect(decoded.duration > 0 && decoded.duration < 30)
            if firstWave == nil { firstWave = wave }
            records.append(["model": provider.modelID, "voice": provider.voice ?? "provider-default",
                "bytes": wave.count, "decoded_seconds": decoded.duration,
                "request_seconds": ProcessInfo.processInfo.systemUptime - start])
        }
        var stt = try #require(settings.audioProviders.first { $0.kind == .stt })
        stt.totalTimeoutSeconds = 120
        let transcript = try await client.transcribe(wav: #require(firstWave), provider: stt)
        #expect(transcript.lowercased().contains("butterfly"))
        records.append(["model": stt.modelID, "transcript": transcript, "microphone_used": false])
        print("LOCAL_SPEECH_RESULTS " + String(decoding: try JSONSerialization.data(withJSONObject: records, options: [.sortedKeys]), as: UTF8.self))
    }

    /// Adds fetched metadata to isolated settings and checks consecutive arithmetic turns on available local models.
    @Test func authorizedLocalModels() async throws {
        let splash = ProcessInfo.processInfo.environment["FC_RUN_SPLASH"] == "1"
        guard splash || ProcessInfo.processInfo.environment["FC_RUN_LOCAL_MODEL_TESTS"] == "1" else { return }
        var provider = ProviderConfig(name: "Synthetic local compatibility", baseURL: "http://127.0.0.1:1235/v1")
        provider.firstByteTimeoutSeconds = 120
        provider.idleTimeoutSeconds = 60
        provider.chatTotalTimeoutSeconds = 300
        provider.imageActionMode = .disabled
        provider.parameters.temperature = 0
        provider.parameters.outputLimitName = .maxTokens
        provider.parameters.outputLimitValue = 1024
        let discovery = try await ModelDiscovery(transport: EphemeralStreamTransport()).discover(provider: provider)
        var records: [[String: Any]] = []
        for modelID in (splash ? ["Qwen4-35B-A3B-OUnc-oQ6e-splash"] : ["Inkling-2-Mini-U-MLX", "Inkling-2-Mini-U-MLX-mtp", "Qwen3.8-27B-U-MLX-8bit"]) {
            let model = try #require(discovery.models.first { $0.id == modelID })
            #expect(model.reportedContextWindow != nil)
            provider.models = [model]
            provider.selectedModelID = modelID
            var settings = AppSettings.initial
            settings.providers = [provider]
            settings.defaultChatProviderID = provider.id
            #expect(try SettingsTransfer.decode(SettingsTransfer.encode(settings)) == settings)
            let coordinator = RequestCoordinator(transport: EphemeralStreamTransport(), assetTransfer: nil)
            let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: coordinator)
            let chatID = store.newChat()
            let turns = modelID.contains("Inkling") ? [("What is 13 times 17? Answer with only the integer.", "221"),
                                                       ("What is 7 times 29? Answer with only the integer.", "203")] :
                                                      [("What is 13 times 17? Answer with only the integer.", "221")]
            for (prompt, expected) in turns {
                let began = ProcessInfo.processInfo.systemUptime
                store.updateDraft(chatID: chatID) { $0.text = prompt }
                #expect(store.send(chatID: chatID) == .started)
                let deadline = began + 310
                while store.activeOperationCount > 0 && ProcessInfo.processInfo.systemUptime < deadline {
                    try await Task.sleep(nanoseconds: 100_000_000)
                }
                if store.activeOperationCount > 0 { store.stop(chatID: chatID) }
                let chat = try #require(store.chats.first)
                let answer = try #require(chat.messages.last)
                guard case .completed = answer.state else {
                    Issue.record("Local synthetic request did not complete for \(modelID)")
                    return
                }
                #expect(answer.answerText.trimmingCharacters(in: .whitespacesAndNewlines) == expected)
                let snapshot = try #require(answer.requestSnapshot)
                let wire = String(decoding: try RequestBuilder().encode(snapshot.body), as: UTF8.self)
                for earlier in chat.messages.dropLast() where !earlier.thoughtText.isEmpty {
                    #expect(!wire.contains(earlier.thoughtText))
                }
                records.append(["model": modelID, "answer": answer.answerText, "expected": expected,
                    "completed": true, "thought_characters": answer.thoughtText.count,
                    "context_window": model.reportedContextWindow ?? 0,
                    "thinking_levels_reported": model.reportedThinking != nil,
                    "seconds": ProcessInfo.processInfo.systemUptime - began])
            }
        }
        let output = try JSONSerialization.data(withJSONObject: records, options: [.sortedKeys])
        print("LOCAL_MODEL_RESULTS " + String(decoding: output, as: UTF8.self))
    }
}
