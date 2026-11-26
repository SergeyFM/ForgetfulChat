// AudioSettingsTests.swift — checks that Settings provider actions expose typed audio profiles.
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Verifies the Settings menu integration without networking or host configuration files.
@Suite(.serialized)
@MainActor
struct AudioSettingsTests {
    /// Confirms the Add TTS and Add STT actions create distinct typed draft profiles and independent defaults.
    @Test func audioMenuAddsTypedProfilesToDraft() throws {
        let store = SettingsStore(repository: AudioSettingsRepository())
        store.loadFromRepository()

        let ttsSelection = addSettingsProvider(.tts, to: store)
        let sttSelection = addSettingsProvider(.stt, to: store)
        guard case .audio(let ttsID) = ttsSelection,
              case .audio(let sttID) = sttSelection else {
            Issue.record("Audio provider actions did not select audio profiles")
            return
        }

        #expect(ttsID != sttID)
        #expect(store.audioProvidersDraft.map(\.kind) == [.tts, .stt])
        #expect(store.draftSettings.defaultTTSProviderID == nil)
        #expect(store.draftSettings.defaultSTTProviderID == nil)
        #expect(store.draftSettings.resolvedTTSProvider?.id == ttsID)
        #expect(store.draftSettings.resolvedSTTProvider?.id == sttID)
        #expect(store.current.audioProviders.isEmpty)

        store.cancelDraft()
        #expect(store.draftSettings.audioProviders.isEmpty)
        #expect(store.current.audioProviders.isEmpty)
    }

    /// Confirms explicit Settings Save persists each operation kind and its matching default.
    @Test func audioMenuProfilesCommitWithIndependentDefaults() async throws {
        let store = SettingsStore(repository: AudioSettingsRepository())
        store.loadFromRepository()
        let ttsSelection = addSettingsProvider(.tts, to: store)
        let sttSelection = addSettingsProvider(.stt, to: store)
        guard case .audio(let ttsID) = ttsSelection,
              case .audio(let sttID) = sttSelection,
              var tts = store.audioProviderDraft(id: ttsID),
              var stt = store.audioProviderDraft(id: sttID) else {
            Issue.record("Audio provider draft was unavailable for editing")
            return
        }

        tts.baseURL = "https://speech.example.invalid/v1"
        tts.modelID = "synthetic-tts-model"
        tts.voice = "synthetic-voice"
        stt.baseURL = "https://speech.example.invalid/v1"
        stt.modelID = "synthetic-stt-model"
        stt.language = "en"
        store.updateAudioProvider(tts)
        store.updateAudioProvider(stt)
        store.setDefaultTTSProvider(id: ttsID)
        store.setDefaultSTTProvider(id: sttID)
        #expect(store.issues.isEmpty)
        #expect(store.current.audioProviders.isEmpty)

        _ = try await store.commit(chatSelections: [], deletionChoices: [:])
        #expect(store.current.audioProviders.map(\.kind) == [.tts, .stt])
        #expect(store.current.defaultTTSProviderID == ttsID)
        #expect(store.current.defaultSTTProviderID == sttID)
    }
}

/// Read-only repository fake used to keep Settings tests independent of user files.
private final class AudioSettingsRepository: ConfigRepository, @unchecked Sendable {
    /// Returns a missing-config state so the test starts without host profiles.
    func load() -> ConfigLoadState { .absent }

    /// Accepts an explicit draft commit without writing files or credentials.
    func save(_ settings: AppSettings) async throws {}

    /// Accepts reset without writing defaults to disk.
    func resetToDefaults() async throws {}

    /// Has no temporary settings files to clean.
    func cleanStaleTempFiles() {}
}
