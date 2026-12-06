// AudioControllerTests.swift — deterministic microphone, provider, playback and Voice Mode lifecycle tests.
import Foundation
import Testing
@testable import ForgetfulChat
import AVFoundation
import SwiftUI
@testable import ForgetfulChatApp

/// Exercises audio orchestration with synthetic capture and playback services only.
@MainActor
struct AudioControllerTests {
    /// Builds a valid provider profile without a real endpoint or credential.
    private func provider(_ kind: AudioProviderKind) -> AudioProviderConfig {
        var value = AudioProviderConfig(kind: kind)
        value.name = kind == .tts ? "Synthetic TTS" : "Synthetic STT"
        value.baseURL = "https://audio.synthetic.invalid/v1"
        value.modelID = kind == .tts ? "synthetic-speech" : "synthetic-transcription"
        if kind == .tts { value.voice = "synthetic-voice" }
        return value
    }

    /// Chat voice choices respect discovery, provider/chat isolation, captured requests and session cleanup without editing Settings.
    @Test func chatVoiceSelectionIsScopedAndValidated() {
        let controller = AudioController()
        var first = provider(.tts)
        first.availableVoices = ["F1", "M1"]
        first.voice = "manual-current"
        var second = provider(.tts)
        second.availableVoices = ["other"]
        var settings = LocalProviderPresets.settings
        settings.audioProviders = [first, second]
        settings.defaultTTSProviderID = first.id
        let chat = UUID(), otherChat = UUID()
        #expect(controller.selectedProvider(kind: .tts, chatID: chat, settings: settings)?.voice == "manual-current")
        controller.setVoice("M1", chatID: chat, provider: first)
        let captured = controller.selectedProvider(kind: .tts, chatID: chat, settings: settings)
        #expect(captured?.voice == "M1")
        #expect(controller.selectedProvider(kind: .tts, chatID: otherChat, settings: settings)?.voice == "manual-current")
        #expect(settings.audioProviders[0].voice == "manual-current")
        controller.setVoice("unlisted", chatID: chat, provider: first)
        #expect(controller.overrideVoice(chatID: chat, provider: first) == "M1")
        controller.setProvider(id: second.id, kind: .tts, chatID: chat, settings: settings)
        #expect(controller.selectedProvider(kind: .tts, chatID: chat, settings: settings)?.voice == second.voice)
        controller.setProvider(id: nil, kind: .tts, chatID: chat, settings: settings)
        #expect(controller.selectedProvider(kind: .tts, chatID: chat, settings: settings)?.voice == "M1")
        controller.setVoice("F1", chatID: chat, provider: first)
        #expect(captured?.voice == "M1")
        controller.setVoice(nil, chatID: chat, provider: first)
        #expect(controller.selectedProvider(kind: .tts, chatID: chat, settings: settings)?.voice == "manual-current")
        controller.setVoice("M1", chatID: chat, provider: first)
        first.availableVoices = ["F1"]
        #expect(controller.overrideVoice(chatID: chat, provider: first) == nil)
        controller.removeChatSelection(chatID: chat)
        first.availableVoices = ["F1", "M1"]
        #expect(controller.overrideVoice(chatID: chat, provider: first) == nil)
        controller.setVoice("M1", chatID: chat, provider: first)
        controller.endSession()
        #expect(controller.overrideVoice(chatID: chat, provider: first) == nil)
    }

    /// Reusing a profile ID for a different model or endpoint never carries its previous session voice across.
    @Test func voiceChoiceDoesNotCrossModelOrEndpointEdits() {
        let controller = AudioController()
        let chat = UUID()
        var speech = provider(.tts)
        speech.availableVoices = ["shared", "first-only"]
        controller.setVoice("shared", chatID: chat, provider: speech)
        let original = speech
        speech.modelID = "second-model"
        #expect(controller.overrideVoice(chatID: chat, provider: speech) == nil)
        controller.setVoice("shared", chatID: chat, provider: speech)
        #expect(controller.overrideVoice(chatID: chat, provider: speech) == "shared")
        #expect(controller.overrideVoice(chatID: chat, provider: original) == nil)
        speech.baseURL = "https://second.synthetic.invalid/v1"
        #expect(controller.overrideVoice(chatID: chat, provider: speech) == nil)
        var second = original
        second.id = UUID()
        second.modelID = "other-model-at-same-service"
        second.availableVoices = ["second-only"]
        second.voice = "second-only"
        var settings = AppSettings.initial
        settings.audioProviders = [original, second]
        settings.defaultTTSProviderID = original.id
        controller.setProvider(id: second.id, kind: .tts, chatID: chat, settings: settings)
        #expect(controller.selectedProvider(kind: .tts, chatID: chat, settings: settings)?.availableVoices == ["second-only"])
        #expect(controller.selectedProvider(kind: .tts, chatID: chat, settings: settings)?.voice == "second-only")
        controller.setProvider(id: nil, kind: .tts, chatID: chat, settings: settings)
        #expect(controller.selectedProvider(kind: .tts, chatID: chat, settings: settings)?.availableVoices == original.availableVoices)
        settings.audioProviders[0].modelID = "edited-model"
        settings.audioProviders[0].availableVoices = ["edited-only"]
        settings.audioProviders[0].voice = "edited-only"
        #expect(controller.selectedProvider(kind: .tts, chatID: chat, settings: settings)?.availableVoices == ["edited-only"])
        #expect(controller.selectedProvider(kind: .tts, chatID: chat, settings: settings)?.voice == "edited-only")
    }

    /// Waits for a main-actor lifecycle transition without blocking async provider work.
    private func waitUntil(
        _ condition: @MainActor () -> Bool,
        iterations: Int = 200
    ) async throws {
        for _ in 0..<iterations {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        throw AudioControllerTestFailure.timedOut
    }

    /// Polls a condition that reads an asynchronous actor-owned budget value.
    private func waitUntilAsync(
        _ condition: @MainActor () async -> Bool,
        iterations: Int = 200
    ) async throws {
        for _ in 0..<iterations {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        throw AudioControllerTestFailure.timedOut
    }

    /// Dictate appends into the latest draft after transcription rather than restoring a stale snapshot.
    @Test func testDictateAppendsToLatestComposerDraft() async throws {
        var settings = AppSettings.initial
        let stt = provider(.stt)
        settings.audioProviders = [stt]
        settings.defaultSTTProviderID = stt.id
        let budget = MemoryBudget()
        let capture = TestAudioCapture()
        let client = TestAudioProvider(transcript: "recognized speech")
        let controller = AudioController(client: client, capture: capture, playback: TestAudioPlayback(), budget: budget)
        let shell = AppShellModel(repository: AudioControllerTestRepository(), budget: budget,
                                  pasteboardOwner: nil, initialSettings: settings, audioController: controller)
        let chatID = shell.newChat()
        shell.chatsStore.updateDraft(chatID: chatID) { $0.text = "draft before listening" }

        shell.toggleDictation(chatID: chatID)
        try await waitUntil { capture.recordingIDs.count == 1 }
        let recordingID = try #require(capture.recordingIDs.first)
        shell.chatsStore.updateDraft(chatID: chatID) { $0.text = "newer text typed while listening" }
        capture.complete(recordingID, with: .success(Data([1, 2, 3])))
        try await waitUntil {
            shell.chatsStore.chats.first(where: { $0.id == chatID })?.draft.text ==
                "newer text typed while listening\nrecognized speech"
        }

        #expect(shell.chatsStore.chats.first(where: { $0.id == chatID })?.draft.text ==
                "newer text typed while listening\nrecognized speech")
        #expect(await budget.reservedBytes == 0)
    }

    /// A denied microphone permission stops before any transcription request and releases capture memory.
    @Test func testPermissionDenialDoesNotCallProvider() async throws {
        let budget = MemoryBudget()
        let capture = TestAudioCapture()
        capture.denyNextCapture = true
        let client = TestAudioProvider()
        let controller = AudioController(client: client, capture: capture, playback: TestAudioPlayback(), budget: budget)
        let chatID = UUID()
        controller.startDictation(chatID: chatID, provider: provider(.stt), networkingEnabled: true) { _, _ in }
        try await waitUntil {
            if case .failed(let failedChatID, _) = controller.status { return failedChatID == chatID }
            return false
        }

        #expect(capture.recordingIDs.isEmpty)
        #expect(await client.transcriptionCount() == 0)
        #expect(await budget.reservedBytes == 0)
        if case .failed(_, let message) = controller.status {
            #expect(message.contains("Microphone access is unavailable"))
        } else {
            Issue.record("Expected a sanitized microphone permission failure")
        }
    }

    /// The composer Stop/Escape route stops audio-only work and remains a no-op when both owners are idle.
    @Test func testStopChatStopsAudioWithoutChatRequest() async throws {
        var settings = AppSettings.initial
        let stt = provider(.stt)
        settings.audioProviders = [stt]
        settings.defaultSTTProviderID = stt.id
        let budget = MemoryBudget()
        let capture = TestAudioCapture()
        let controller = AudioController(client: TestAudioProvider(), capture: capture,
                                         playback: TestAudioPlayback(), budget: budget)
        let shell = AppShellModel(repository: AudioControllerTestRepository(), budget: budget,
                                  pasteboardOwner: nil, initialSettings: settings, audioController: controller)
        let chatID = shell.newChat()
        shell.toggleDictation(chatID: chatID)
        try await waitUntil { capture.recordingIDs.count == 1 }

        #expect(shell.chatsStore.activeOperations[chatID] == nil)
        #expect(shell.stopChat(chatID: chatID))
        #expect(controller.status == .idle)
        try await waitUntilAsync { await budget.reservedBytes == 0 }
        #expect(await budget.reservedBytes == 0)
        #expect(!shell.stopChat(chatID: chatID))
    }

    /// A late capture completion from a stopped generation cannot transcribe or replace the next operation.
    @Test func testStaleCaptureCompletionCannotAffectReplacementGeneration() async throws {
        let budget = MemoryBudget()
        let capture = TestAudioCapture()
        let client = TestAudioProvider()
        let controller = AudioController(client: client, capture: capture, playback: TestAudioPlayback(), budget: budget)
        let chatID = UUID()
        var transcripts: [String] = []
        let receive: @MainActor (UUID, String) -> Void = { _, text in transcripts.append(text) }

        controller.startDictation(chatID: chatID, provider: provider(.stt), networkingEnabled: true, onTranscript: receive)
        try await waitUntil { capture.recordingIDs.count == 1 }
        let staleID = try #require(capture.recordingIDs.first)
        controller.stop(chatID: chatID)
        try await waitUntilAsync { await budget.reservedBytes == 0 }

        controller.startDictation(chatID: chatID, provider: provider(.stt), networkingEnabled: true, onTranscript: receive)
        try await waitUntil { capture.recordingIDs.count == 2 }
        let currentID = try #require(capture.recordingIDs.dropFirst().first)
        capture.complete(staleID, with: .success(Data([0])))
        await Task.yield()
        #expect(await client.transcriptionCount() == 0)
        #expect(controller.isRecordingDictation(chatID: chatID))

        capture.complete(currentID, with: .success(Data([1])))
        try await waitUntil { transcripts == ["recognized speech"] }
        #expect(transcripts == ["recognized speech"])
        try await waitUntilAsync { await budget.reservedBytes == 0 }
        #expect(await budget.reservedBytes == 0)
    }

    /// A canceled synthesis request releases its encoded-transfer lease and never starts playback.
    @Test func testStopDuringSynthesisCancelsRequestAndReleasesBudget() async throws {
        let budget = MemoryBudget()
        let client = TestAudioProvider(holdSynthesis: true)
        let playback = TestAudioPlayback()
        let controller = AudioController(client: client, capture: TestAudioCapture(), playback: playback, budget: budget)
        let chatID = UUID()
        controller.speak(text: "exact block text", chatID: chatID, messageID: UUID(), provider: provider(.tts), networkingEnabled: true)
        try await waitUntil {
            if case .synthesizing(let activeChatID, _) = controller.status { return activeChatID == chatID }
            return false
        }
        try await waitUntilAsync { await budget.reservedBytes == Int64(AudioLimits.synthesisResponseMaxBytes) }

        #expect(await budget.reservedBytes == Int64(AudioLimits.synthesisResponseMaxBytes))
        controller.stop(chatID: chatID)
        try await waitUntilAsync { await budget.reservedBytes == 0 }

        #expect(await budget.reservedBytes == 0)
        #expect(playback.playCount == 0)
        #expect(controller.status == .idle)
    }

    /// A first sentence starts playback before feed completion, and preempted silent capture never reaches STT.
    @Test func testVoiceModeDoesNotRecordDuringPlayback() async throws {
        let budget = MemoryBudget()
        let capture = TestAudioCapture()
        let client = TestAudioProvider()
        let playback = TestAudioPlayback(holdPlayback: true)
        let controller = AudioController(client: client, capture: capture, playback: playback, budget: budget)
        let chatID = UUID()
        var sentTranscripts: [String] = []
        controller.startVoiceMode(
            chatID: chatID,
            sttProvider: provider(.stt),
            ttsProvider: provider(.tts),
            networkingEnabled: true,
            submitTranscript: { _, text in sentTranscripts.append(text); return TextSubmissionReceipt(result: .started, userMessageID: UUID(), assistantMessageID: UUID()) },
            awaitAssistant: { _, _, _, emit in
                try await emit(.answer, "assistant response.")
                try await Task.sleep(for: .seconds(30))
                return true
            }
        )
        try await waitUntil { capture.recordingIDs.count == 1 }
        let recordingID = try #require(capture.recordingIDs.first)
        capture.complete(recordingID, with: .success(Data([4, 5, 6])))
        try await waitUntil {
            if case .speaking(let activeChatID, _) = controller.status { return activeChatID == chatID }
            return false
        }

        #expect(sentTranscripts == ["recognized speech"])
        #expect(await client.synthesizedTexts() == ["assistant response."])
        #expect(capture.recordingIDs.count == 2)
        #expect(capture.activeCaptureCount == 0)
        #expect(await client.transcriptionCount() == 1)
        #expect(playback.playCount == 1)
        controller.stop(chatID: chatID)
        try await waitUntilAsync { await budget.reservedBytes == 0 }
        #expect(await budget.reservedBytes == 0)
    }

    /// Mute discards capture, keeps admitted speech alive, and permits pause/stop without restarting the microphone.
    @Test func voiceMuteAndPauseHaveIndependentLifecycles() async throws {
        let budget = MemoryBudget()
        let capture = TestAudioCapture()
        let playback = TestAudioPlayback(holdPlayback: true)
        let client = TestAudioProvider()
        let controller = AudioController(client: client, capture: capture, playback: playback, budget: budget)
        let chat = UUID(), message = UUID()
        var sent = 0
        controller.startVoiceMode(chatID: chat, sttProvider: provider(.stt), ttsProvider: provider(.tts), networkingEnabled: true,
            submitTranscript: { _, _ in sent += 1; return TextSubmissionReceipt(result: .started, userMessageID: UUID(), assistantMessageID: message) },
            awaitAssistant: { _, _, _, emit in
                try await emit(.answer, "Synthetic reply.")
                try await Task.sleep(for: .seconds(30))
                return true
            })
        try await waitUntil { capture.activeCaptureCount == 1 }
        controller.toggleVoiceMute(chatID: chat)
        #expect(controller.isVoiceMuted)
        try await waitUntil { capture.activeCaptureCount == 0 }
        try await Task.sleep(for: .milliseconds(70))
        #expect(capture.recordingIDs.count == 1)
        #expect(sent == 0)
        #expect(await client.transcriptionCount() == 0)
        controller.toggleVoiceMute(chatID: chat)
        try await waitUntil { capture.activeCaptureCount == 1 }
        capture.complete(try #require(capture.recordingIDs.last), with: .success(Data([1])))
        try await waitUntil { playback.playCount == 1 }
        #expect(sent == 1)
        #expect(controller.isSpeakingMessage(chatID: chat, messageID: message))
        controller.toggleSpeechPause(chatID: chat)
        #expect(controller.isSpeechPaused)
        #expect(playback.pauseCount == 1)
        controller.toggleVoiceMute(chatID: chat)
        #expect(controller.isVoiceMuted)
        #expect(capture.activeCaptureCount == 0)
        #expect(controller.isSpeechPaused)
        controller.toggleSpeechPause(chatID: chat, messageID: message)
        #expect(!controller.isSpeechPaused)
        #expect(playback.resumeCount == 1)
        controller.stop(chatID: chat)
        try await waitUntilAsync { await budget.reservedBytes == 0 }
        #expect(!controller.isSpeechPaused && !controller.isVoiceMuted)
        #expect(!controller.isVoiceModeActive(chatID: chat))
    }

    /// The rendered production chat keeps one Voice Mode stop and places mute/finish/pause before the voice picker.
    @Test func voiceModeControlsAreAdjacentAndHaveOneStop() async throws {
        _ = NSApplication.shared
        var settings = LocalProviderPresets.settings
        let stt = provider(.stt)
        var tts = provider(.tts)
        tts.availableVoices = ["synthetic-voice", "other-voice"]
        settings.audioProviders = [stt, tts]
        settings.defaultSTTProviderID = stt.id
        settings.defaultTTSProviderID = tts.id
        let budget = MemoryBudget()
        let capture = TestAudioCapture()
        let controller = AudioController(client: TestAudioProvider(), capture: capture, playback: TestAudioPlayback(), budget: budget)
        let shell = AppShellModel(repository: AudioControllerTestRepository(), budget: budget, pasteboardOwner: nil,
                                  initialSettings: settings, audioController: controller)
        let chat = shell.newChat()
        controller.startVoiceMode(chatID: chat, sttProvider: stt, ttsProvider: tts, networkingEnabled: true,
            submitTranscript: { _, _ in TextSubmissionReceipt(result: .started, userMessageID: UUID(), assistantMessageID: UUID()) },
            awaitAssistant: { _, _, _, _ in true })
        try await waitUntil { capture.activeCaptureCount == 1 }
        let hosting = NSHostingView(rootView: ChatDetailView(shell: shell, audioController: controller, chatID: chat, openSettings: {}))
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 1000, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.title = "Synthetic Voice Mode layout"
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        defer { shell.endSessionOnce(); window.orderOut(nil); window.contentView = nil; window.close() }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ForgetfulChat-voice-layout-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("scripts/voice-layout-driver.swift")
        let binary = directory.appendingPathComponent("voice-layout-driver")
        let compiler = Process()
        compiler.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        compiler.arguments = ["swiftc", "-parse-as-library", "-module-cache-path", directory.appendingPathComponent("cache").path,
                              source.path, "-o", binary.path]
        compiler.standardOutput = FileHandle.nullDevice
        compiler.standardError = FileHandle.nullDevice
        try compiler.run()
        let compilationDeadline = ProcessInfo.processInfo.systemUptime + 60
        while compiler.isRunning && ProcessInfo.processInfo.systemUptime < compilationDeadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        if compiler.isRunning { compiler.terminate() }
        compiler.waitUntilExit()
        try #require(compiler.terminationStatus == 0)
        let driver = Process()
        driver.executableURL = binary
        driver.arguments = [String(ProcessInfo.processInfo.processIdentifier)]
        if let destination = ProcessInfo.processInfo.environment["FC_VOICE_LAYOUT_SCREENSHOT"] { driver.arguments?.append(destination) }
        let output = Pipe()
        driver.standardOutput = output
        driver.standardError = FileHandle.nullDevice
        try driver.run()
        let deadline = ProcessInfo.processInfo.systemUptime + 12
        let timer = Timer(timeInterval: 0.05, repeats: true) { timer in
            MainActor.assumeIsolated {
                guard !driver.isRunning || ProcessInfo.processInfo.systemUptime >= deadline else { return }
                if driver.isRunning { driver.terminate() }
                timer.invalidate()
                NSApp.stop(nil)
                if let wake = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(wake, atStart: false) }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        // Only an external AX client sees SwiftUI's unignored accessibility tree. Keep its server's native loop alive.
        NSApp.run()
        timer.invalidate()
        driver.waitUntilExit()
        let recordBytes = output.fileHandleForReading.readDataToEndOfFile()
        let record = try JSONSerialization.jsonObject(with: recordBytes) as? [String: Any]
        if let destination = ProcessInfo.processInfo.environment["FC_VOICE_LAYOUT_SCREENSHOT"] {
            try recordBytes.write(to: URL(fileURLWithPath: destination).deletingLastPathComponent().appendingPathComponent("voice-layout-result.json"), options: .atomic)
        }
        #expect(driver.terminationStatus == 0)
        #expect(record?["one_voice_mode_stop"] as? Bool == true)
        #expect(record?["controls_adjacent_before_voice_picker"] as? Bool == true)
        controller.stop(chatID: chat)
        try await waitUntilAsync { await budget.reservedBytes == 0 }
    }

    /// A mute during a pending STT request discards its result and prevents automatic input from restarting.
    @Test func muteDuringTranscriptionDiscardsPendingTurn() async throws {
        let capture = TestAudioCapture()
        let client = TestAudioProvider(holdTranscription: true)
        let budget = MemoryBudget()
        let controller = AudioController(client: client, capture: capture, playback: TestAudioPlayback(), budget: budget)
        let chat = UUID()
        var sent = 0
        controller.startVoiceMode(chatID: chat, sttProvider: provider(.stt), ttsProvider: provider(.tts), networkingEnabled: true,
            submitTranscript: { _, _ in sent += 1; return TextSubmissionReceipt(result: .started, userMessageID: UUID(), assistantMessageID: UUID()) },
            awaitAssistant: { _, _, _, _ in true })
        try await waitUntil { capture.activeCaptureCount == 1 }
        capture.complete(try #require(capture.recordingIDs.last), with: .success(Data([1])))
        try await waitUntilAsync { await client.transcriptionCount() == 1 }
        controller.toggleVoiceMute(chatID: chat)
        try await Task.sleep(for: .milliseconds(70))
        #expect(sent == 0)
        #expect(capture.activeCaptureCount == 0)
        #expect(controller.isVoiceModeActive(chatID: chat))
        #expect(controller.isVoiceMuted)
        controller.stop(chatID: chat)
        try await waitUntilAsync { await budget.reservedBytes == 0 }
    }

    /// Mute before the initial capture task runs cannot turn the session into a terminal cancellation failure.
    @Test func immediateMuteAndUnmuteRemainActive() async throws {
        let capture = TestAudioCapture()
        let budget = MemoryBudget()
        let controller = AudioController(client: TestAudioProvider(), capture: capture, playback: TestAudioPlayback(), budget: budget)
        let chat = UUID()
        controller.startVoiceMode(chatID: chat, sttProvider: provider(.stt), ttsProvider: provider(.tts), networkingEnabled: true,
            submitTranscript: { _, _ in TextSubmissionReceipt(result: .started, userMessageID: UUID(), assistantMessageID: UUID()) },
            awaitAssistant: { _, _, _, _ in true })
        controller.toggleVoiceMute(chatID: chat)
        try await Task.sleep(for: .milliseconds(70))
        #expect(controller.isVoiceModeActive(chatID: chat))
        #expect(capture.activeCaptureCount == 0)
        controller.toggleVoiceMute(chatID: chat)
        try await waitUntil { capture.activeCaptureCount == 1 }
        controller.stop(chatID: chat)
        try await waitUntilAsync { await budget.reservedBytes == 0 }
    }

    /// Unsuccessful or empty recognition never creates an unrelated queued voice turn.
    @Test func testEmptyRecognitionDoesNotSendVoiceTurn() async throws {
        let budget = MemoryBudget()
        let capture = TestAudioCapture()
        let client = TestAudioProvider(transcript: "   ")
        let controller = AudioController(client: client, capture: capture, playback: TestAudioPlayback(), budget: budget)
        let chatID = UUID()
        var sends = 0
        controller.startVoiceMode(
            chatID: chatID,
            sttProvider: provider(.stt),
            ttsProvider: provider(.tts),
            networkingEnabled: true,
            submitTranscript: { _, _ in sends += 1; return TextSubmissionReceipt(result: .started, userMessageID: UUID(), assistantMessageID: UUID()) },
            awaitAssistant: { _, _, _, emit in try await emit(.answer, "unexpected"); return true }
        )
        try await waitUntil { capture.recordingIDs.count == 1 }
        let recordingID = try #require(capture.recordingIDs.first)
        capture.complete(recordingID, with: .success(Data([7])))
        try await waitUntil { capture.recordingIDs.count == 2 }

        #expect(sends == 0)
        #expect(await client.synthesizedTexts().isEmpty)
        #expect(controller.isVoiceModeActive(chatID: chatID))
        controller.stop(chatID: chatID)
        try await waitUntilAsync { await budget.reservedBytes == 0 }
        #expect(await budget.reservedBytes == 0)
    }

    /// A failed chat response becomes a visible unsuccessful-turn state and is never sent to TTS.
    @Test func testFailedAssistantTurnDoesNotStartSpeech() async throws {
        let budget = MemoryBudget()
        let capture = TestAudioCapture()
        let client = TestAudioProvider()
        let controller = AudioController(client: client, capture: capture, playback: TestAudioPlayback(), budget: budget)
        let chatID = UUID()
        controller.startVoiceMode(
            chatID: chatID,
            sttProvider: provider(.stt),
            ttsProvider: provider(.tts),
            networkingEnabled: true,
            submitTranscript: { _, _ in TextSubmissionReceipt(result: .started, userMessageID: UUID(), assistantMessageID: UUID()) },
            awaitAssistant: { _, _, _, _ in throw AudioOperationFailure.assistantRequestFailed }
        )
        try await waitUntil { capture.recordingIDs.count == 1 }
        let recordingID = try #require(capture.recordingIDs.first)
        capture.complete(recordingID, with: .success(Data([8])))
        try await waitUntil {
            if case .failed(let failedChatID, _) = controller.status { return failedChatID == chatID }
            return false
        }

        #expect(await client.synthesizedTexts().isEmpty)
        if case .failed(_, let message) = controller.status {
            #expect(message.contains("chat response did not complete"))
        } else {
            Issue.record("Expected a visible failed-turn message")
        }
        try await waitUntilAsync { await budget.reservedBytes == 0 }
        #expect(await budget.reservedBytes == 0)
    }

    /// A canceled pending system permission is detached before a replacement request starts; late callbacks are ignored.
    @Test func testHeldPermissionCancellationAndRestartIgnoresLateCallback() async throws {
        let authorization = TestMicrophoneAuthorization()
        let service = NativeAudioCaptureService(authorization: authorization)
        let first = Task { @MainActor in try await service.record(intent: .dictate, onStarted: {}) }
        try await waitUntil { authorization.pendingCount == 1 }
        service.cancel()
        let firstResult = await first.result
        #expect(isCancellation(firstResult))

        let second = Task { @MainActor in try await service.record(intent: .dictate, onStarted: {}) }
        try await waitUntil { authorization.pendingCount == 2 }
        authorization.complete(at: 0, allowed: true)
        await Task.yield()
        #expect(service.isWaitingForPermission)
        service.cancel()
        let secondResult = await second.result
        #expect(isCancellation(secondResult))
        authorization.complete(at: 1, allowed: true)
        await Task.yield()
        #expect(!service.isWaitingForPermission)
    }

    /// Downmixes finite stereo samples, clamps out-of-range input and encodes a valid little-endian PCM16 WAV.
    @Test func testNativePCMDownmixClampAndWAVBytes() throws {
        let format = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 8_000,
                                                channels: 2, interleaved: false))
        let input = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 3))
        input.frameLength = 3
        let channels = try #require(input.floatChannelData)
        channels[0][0] = 0.2
        channels[1][0] = .nan
        channels[0][1] = 0.2
        channels[1][1] = .infinity
        channels[0][2] = 2
        channels[1][2] = 2

        let capture = AudioCaptureBuffer(sampleRate: 8_000, channels: 2, maximumDuration: 1)
        #expect(!capture.append(input, endpointSilence: false))
        let wav = try capture.makeWAV()

        #expect(String(decoding: wav.prefix(4), as: UTF8.self) == "RIFF")
        #expect(String(decoding: wav[8..<12], as: UTF8.self) == "WAVE")
        #expect(littleEndianUInt32(wav, at: 24) == 8_000)
        #expect(littleEndianUInt32(wav, at: 40) == 6)
        #expect(littleEndianInt16(wav, at: 44) == 3_277)
        #expect(littleEndianInt16(wav, at: 46) == 3_277)
        #expect(littleEndianInt16(wav, at: 48) == 32_767)
        #expect(wav.count == 50)
    }

    /// Voice silence endpointing uses a configurable sample threshold and capture stops at its frame cap.
    @Test func testNativeCaptureSilenceEndpointAndDurationLimit() throws {
        let mono = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 8_000,
                                              channels: 1, interleaved: false))
        let speech = try #require(AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: 1))
        speech.frameLength = 1
        speech.floatChannelData![0][0] = 0.5
        let firstSilence = try #require(AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: 7_192))
        firstSilence.frameLength = 7_192
        firstSilence.floatChannelData![0].update(repeating: 0, count: 7_192)
        let finalSilence = try #require(AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: 8))
        finalSilence.frameLength = 8
        finalSilence.floatChannelData![0].update(repeating: 0, count: 8)

        let endpointCapture = AudioCaptureBuffer(sampleRate: 8_000, channels: 1, maximumDuration: 1, silenceSeconds: 0.9)
        #expect(!endpointCapture.append(speech, endpointSilence: true))
        #expect(!endpointCapture.append(firstSilence, endpointSilence: true))
        #expect(endpointCapture.append(finalSilence, endpointSilence: true))
        endpointCapture.discard()

        let fullSecond = try #require(AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: 8_000))
        fullSecond.frameLength = 8_000
        fullSecond.floatChannelData![0].update(repeating: 0.2, count: 8_000)
        let durationCapture = AudioCaptureBuffer(sampleRate: 8_000, channels: 1, maximumDuration: 1, silenceSeconds: 0.9)
        #expect(durationCapture.append(fullSecond, endpointSilence: false))
        durationCapture.discard()
    }

    /// Whole-answer speech longer than the former single-request cap is emitted as ordered bounded chunks.
    @Test func testLongManualSpeechUsesBoundedOrderedChunks() async throws {
        let budget = MemoryBudget()
        let client = TestAudioProvider()
        let controller = AudioController(client: client, capture: TestAudioCapture(), playback: TestAudioPlayback(), budget: budget)
        let text = String(repeating: "界", count: 9_000) + ". Final remainder"
        controller.speak(text: text, chatID: UUID(), messageID: UUID(), provider: provider(.tts), networkingEnabled: true)
        try await waitUntil { controller.status == .idle }
        let requests = await client.synthesizedTexts()
        #expect(requests.count > 20)
        #expect(requests.joined() == text)
        #expect(requests.allSatisfy { $0.utf8.count <= 1_027 })
        #expect(await budget.reservedBytes == 0)
    }

    /// Segmentation preserves Unicode and paragraph separation while withholding an unfinished sentence.
    @Test func testIncrementalSpeechKeepsRemainderAndParagraphs() async throws {
        let segmenter = AudioSpeechSegmenter(speed: 0.25)
        var emitted: [String] = []
        try await segmenter.append("First sentence.\n\nunfinished", source: .answer) { _, text in emitted.append(text) }
        #expect(emitted == ["First sentence."])
        try await segmenter.append(" tail", source: .answer) { _, text in emitted.append(text) }
        try await segmenter.finish { _, text in emitted.append(text) }
        #expect(emitted.joined() == "First sentence.\n\nunfinished tail")
    }

    /// Thought speech defaults off, can be enabled per chat, and never filters an explicit selection.
    @Test func testThoughtVoicingOptionAndExplicitSelection() async throws {
        let client = TestAudioProvider()
        let controller = AudioController(client: client, capture: TestAudioCapture(), playback: TestAudioPlayback())
        let chatID = UUID()
        let segments = [AudioSpeechText(source: .thought, text: "Synthetic thought."),
                        AudioSpeechText(source: .answer, text: "Public answer.")]
        #expect(!controller.voiceModeThoughtVoicingEnabled(chatID: chatID))
        controller.speakSegments(segments, chatID: chatID, messageID: UUID(), provider: provider(.tts), networkingEnabled: true)
        try await waitUntil { controller.status == .idle }
        #expect(await client.synthesizedTexts() == ["Public answer."])
        controller.setVoiceModeThoughtVoicingEnabled(true, chatID: chatID)
        controller.speakSegments(segments, chatID: chatID, messageID: UUID(), provider: provider(.tts), networkingEnabled: true)
        try await waitUntil { controller.status == .idle }
        #expect(await client.synthesizedTexts() == ["Public answer.", "Synthetic thought.", "Public answer."])
        controller.setVoiceModeThoughtVoicingEnabled(false, chatID: chatID)
        controller.speakSegments([AudioSpeechText(source: .selection, text: "Synthetic thought.")],
            chatID: chatID, messageID: UUID(), provider: provider(.tts), networkingEnabled: true)
        try await waitUntil { controller.status == .idle }
        #expect(await client.synthesizedTexts() == ["Public answer.", "Synthetic thought.", "Public answer.", "Synthetic thought."])
    }

    /// Reads one little-endian 32-bit WAV header field without alignment assumptions.
    private func littleEndianUInt32(_ data: Data, at offset: Int) -> UInt32 {
        (0..<4).reduce(0) { value, byte in value | UInt32(data[offset + byte]) << UInt32(byte * 8) }
    }

    /// Reads one little-endian signed PCM16 sample without alignment assumptions.
    private func littleEndianInt16(_ data: Data, at offset: Int) -> Int16 {
        let value = UInt16(data[offset]) | UInt16(data[offset + 1]) << 8
        return Int16(bitPattern: value)
    }

    /// Identifies task cancellation without depending on localized error text.
    private func isCancellation(_ result: Result<AudioCapturedAudio, any Error>) -> Bool {
        if case .failure(let error) = result { return error is CancellationError }
        return false
    }

}

/// Marks a bounded asynchronous test wait that did not reach its requested lifecycle transition.
private enum AudioControllerTestFailure: Error {
    /// The operation stayed in its prior or failed state throughout the test's polling window.
    case timedOut
}

/// Holds synthetic WAV completions so tests can drive capture and stale callback ordering.
@MainActor
private final class TestAudioCapture: AudioCaptureManaging {
    private var waiters: [UUID: CheckedContinuation<AudioCapturedAudio, any Error>] = [:]
    private(set) var recordingIDs: [UUID] = []
    var denyNextCapture = false
    /// Number of live microphone continuations, independent of completed capture history.
    var activeCaptureCount: Int { waiters.count }

    /// Suspends until the test supplies bytes, or throws one configured permission failure.
    func record(intent: AudioCaptureIntent, onStarted: @escaping @MainActor () -> Void) async throws -> AudioCapturedAudio {
        if denyNextCapture {
            denyNextCapture = false
            throw AudioCaptureFailure.permissionDenied
        }
        let id = UUID()
        recordingIDs.append(id)
        onStarted()
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<AudioCapturedAudio, any Error>) in
            waiters[id] = continuation
        }
    }

    /// Completes one specific capture while ignoring a stale or already canceled ID.
    func complete(_ id: UUID, with result: Result<Data, any Error>) {
        guard let continuation = waiters.removeValue(forKey: id) else { return }
        switch result {
        case .success(let data): continuation.resume(returning: .speech(data))
        case .failure(let error): continuation.resume(throwing: error)
        }
    }

    /// Completes one specific capture as detected silence for playback-preemption tests.
    func completeSilently(_ id: UUID) {
        guard let continuation = waiters.removeValue(forKey: id) else { return }
        continuation.resume(returning: .silence)
    }

    /// Finishes the oldest active utterance with a small synthetic WAV-shaped buffer.
    func finish() {
        guard let id = waiters.keys.first else { return }
        completeSilently(id)
    }

    /// Cancels active capture continuations exactly once.
    func cancel() {
        let active = Array(waiters.keys)
        for id in active { complete(id, with: .failure(CancellationError())) }
    }
}

/// Returns synthetic transcription text and records speech requests without networking.
private actor TestAudioProvider: AudioProviderServing {
    private let transcript: String
    private let holdSynthesis: Bool
    private let holdTranscription: Bool
    private var transcriptionWaiter: CheckedContinuation<String, any Error>?
    private var transcriptions = 0
    private var synthesisRequests: [String] = []
    private var synthesisWaiter: CheckedContinuation<Data, any Error>?

    /// Creates a provider spy with an optional held synthesis continuation.
    init(transcript: String = "recognized speech", holdSynthesis: Bool = false, holdTranscription: Bool = false) {
        self.transcript = transcript
        self.holdSynthesis = holdSynthesis
        self.holdTranscription = holdTranscription
    }

    /// Counts the WAV operation and returns its configured synthetic recognition.
    func transcribe(wav: Data, provider: AudioProviderConfig) async throws -> String {
        transcriptions += 1
        guard holdTranscription else { return transcript }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { transcriptionWaiter = $0 }
        } onCancel: { Task { await self.cancelTranscription() } }
    }

    /// Resolves a held transcription when its capture task is muted or stopped.
    private func cancelTranscription() {
        let waiter = transcriptionWaiter
        transcriptionWaiter = nil
        waiter?.resume(throwing: CancellationError())
    }

    /// Captures exact spoken text and returns synthetic bytes or waits for cancellation.
    func synthesize(text: String, provider: AudioProviderConfig) async throws -> Data {
        synthesisRequests.append(text)
        guard holdSynthesis else { return Data([0x49, 0x44, 0x33, 0]) }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, any Error>) in
                synthesisWaiter = continuation
            }
        } onCancel: {
            Task { await self.cancelSynthesis() }
        }
    }

    /// Completes held synthesis with cancellation when its owning controller is stopped.
    private func cancelSynthesis() {
        guard let waiter = synthesisWaiter else { return }
        synthesisWaiter = nil
        waiter.resume(throwing: CancellationError())
    }

    /// Returns the number of transcription requests received.
    func transcriptionCount() -> Int { transcriptions }

    /// Returns the exact speech block texts received by this synthetic provider.
    func synthesizedTexts() -> [String] { synthesisRequests }
}

/// Holds playback until explicitly completed or stopped by the controller.
@MainActor
private final class TestAudioPlayback: AudioPlaybackManaging {
    private var waiter: CheckedContinuation<Void, any Error>?
    private let holdPlayback: Bool
    private(set) var playCount = 0
    private(set) var pauseCount = 0
    private(set) var resumeCount = 0

    /// Creates an immediately finishing player or a held player for sequencing checks.
    init(holdPlayback: Bool = false) { self.holdPlayback = holdPlayback }

    /// Records playback and optionally suspends until stop or test completion.
    func play(data: Data) async throws {
        playCount += 1
        guard holdPlayback else { return }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            waiter = continuation
        }
    }

    /// Records a pause without completing the held decoder.
    func pause() { pauseCount += 1 }

    /// Records resume without changing its held completion.
    func resume() { resumeCount += 1 }

    /// Cancels the current synthetic player once.
    func stop() {
        guard let waiter else { return }
        self.waiter = nil
        waiter.resume(throwing: CancellationError())
    }
}

/// Stores deferred permission callbacks to test cancellation without touching a microphone device.
@MainActor
private final class TestMicrophoneAuthorization: MicrophoneAuthorizationManaging {
    private var completions: [@Sendable (Bool) -> Void] = []
    var pendingCount: Int { completions.count }

    /// Keeps permission pending until a test chooses the corresponding callback.
    func authorizationStatus() -> AVAuthorizationStatus { .notDetermined }

    /// Records each OS-style permission response closure for later delivery.
    func requestAccess(completion: @escaping @Sendable (Bool) -> Void) {
        completions.append(completion)
    }

    /// Delivers one held callback, including a late response from a canceled operation.
    func complete(at index: Int, allowed: Bool) {
        guard completions.indices.contains(index) else { return }
        completions[index](allowed)
    }
}

/// Uses an absent settings repository so the fixture never persists local state.
private struct AudioControllerTestRepository: ConfigRepository {
    /// Returns a missing configuration and lets the injected settings become defaults.
    func load() -> ConfigLoadState { .absent }
    /// Accepts no-op test saves.
    func save(_ settings: AppSettings) async throws {}
    /// Accepts no-op test resets.
    func resetToDefaults() async throws {}
    /// Has no retained temp files.
    func cleanStaleTempFiles() {}
}
