// LiveSpeakTests.swift — explicit read-along speech, bounded source draining and settings-independent audio ownership.
import Foundation
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Holds production chat events and synthetic playback to verify reading at, behind and ahead of streaming generation.
@MainActor
struct LiveSpeakTests {
    /// Enabling during generation reads the existing prefix and future typed replies, without starting Voice Mode.
    @Test func readRepliesFollowsCurrentAndFutureAnswers() async throws {
        let fixture = Fixture()
        defer { fixture.shell.endSessionOnce() }
        let id = fixture.shell.newChat()
        fixture.shell.chatsStore.updateDraft(chatID: id) { $0.text = "First question" }
        #expect(fixture.shell.send(chatID: id) == .started)
        try await wait { fixture.transport.handle != nil }
        fixture.transport.append("Current answer.")
        try await wait { fixture.shell.chatsStore.chats.first?.messages.last?.answerText == "Current answer." }
        fixture.shell.toggleReadReplies(chatID: id)
        #expect(fixture.shell.readRepliesChatID == id)
        #expect(!fixture.audio.isVoiceModeActive(chatID: id))
        try await wait { fixture.playback.isPlaying }
        #expect(await fixture.client.texts() == ["Current answer."])
        fixture.transport.finish()
        try await wait { fixture.shell.chatsStore.chats.first?.messages.last?.state == .completed }
        fixture.playback.finish()
        try await wait { fixture.audio.status == .idle }
        let firstHandle = fixture.transport.handle
        fixture.shell.chatsStore.updateDraft(chatID: id) { $0.text = "Second question" }
        #expect(fixture.shell.send(chatID: id) == .started)
        try await wait { fixture.transport.handle !== firstHandle }
        fixture.transport.append("Next answer.")
        fixture.transport.finish()
        try await wait { fixture.playback.isPlaying }
        #expect(await fixture.client.texts() == ["Current answer.", "Next answer."])
        fixture.shell.stopAudio(chatID: id)
        #expect(fixture.shell.readRepliesChatID == nil)
        try await waitBudget(fixture.budget)
    }

    /// The reply-only follower applies Speak thoughts before synthesis, for both checkbox states.
    @Test func readRepliesHonorsSpeakThoughts() async throws {
        for enabled in [false, true] {
            let fixture = Fixture()
            defer { fixture.shell.endSessionOnce() }
            let id = fixture.shell.newChat()
            fixture.audio.setVoiceModeThoughtVoicingEnabled(enabled, chatID: id)
            fixture.shell.chatsStore.updateDraft(chatID: id) { $0.text = "Synthetic thoughts request" }
            #expect(fixture.shell.send(chatID: id) == .started)
            try await wait { fixture.transport.handle != nil }
            fixture.transport.appendThought("A thought.")
            fixture.transport.append("An answer.")
            try await wait { fixture.shell.chatsStore.chats.first?.messages.last?.answerText == "An answer." }
            fixture.shell.toggleReadReplies(chatID: id)
            fixture.transport.finish()
            try await wait { fixture.playback.isPlaying }
            if enabled {
                #expect(await fixture.client.texts().first == "A thought.")
                fixture.playback.finish()
                try await wait { fixture.playback.isPlaying }
            }
            fixture.playback.finish()
            try await wait { fixture.audio.status == .idle }
            #expect(await fixture.client.texts() == (enabled ? ["A thought.", "An answer."] : ["An answer."]))
            fixture.shell.stopAudio(chatID: id)
            try await waitBudget(fixture.budget)
        }
    }

    /// An idle mode owns no capture; navigation cancels it before another chat can receive speech.
    @Test func readRepliesDoesNotListenAndStopsOnNavigation() async throws {
        let fixture = Fixture()
        defer { fixture.shell.endSessionOnce() }
        let id = fixture.shell.newChat()
        fixture.shell.toggleReadReplies(chatID: id)
        try await Task.sleep(for: .milliseconds(150))
        #expect(fixture.audio.status == .idle)
        #expect(await fixture.client.texts().isEmpty)
        _ = fixture.shell.newChat()
        #expect(fixture.shell.readRepliesChatID == nil)
        #expect(fixture.audio.status == .idle)
        try await waitBudget(fixture.budget)
    }

    /// Speak starts at the beginning, waits when caught up, continues through Settings and drains the final remainder exactly once.
    @Test func speakFollowsReplyAndSurvivesSettings() async throws {
        let fixture = Fixture()
        defer { fixture.shell.endSessionOnce() }
        let id = fixture.shell.newChat()
        fixture.shell.chatsStore.updateDraft(chatID: id) { $0.text = "Synthetic read-along request" }
        #expect(fixture.shell.send(chatID: id) == .started)
        try await wait { fixture.transport.handle != nil }
        fixture.transport.append("First sentence.")
        try await wait { fixture.shell.chatsStore.chats.first?.messages.last?.answerText == "First sentence." }
        let target = try #require(fixture.shell.chatsStore.chats.first?.messages.last?.id)
        fixture.shell.speakAnswer(chatID: id, messageID: target)
        try await wait { fixture.playback.isPlaying }
        #expect(await fixture.client.texts() == ["First sentence."])
        fixture.shell.openSettings()
        #expect(fixture.shell.route == .settings)
        #expect(fixture.playback.isPlaying)
        #expect(fixture.playback.stopCount == 0)
        fixture.playback.finish()
        try await wait {
            if case .waitingForAssistant = fixture.audio.status { return true }
            return false
        }
        #expect(await fixture.client.texts() == ["First sentence."])
        fixture.transport.append(" Second sentence.")
        try await wait { fixture.playback.isPlaying }
        #expect(await fixture.client.texts() == ["First sentence.", " Second sentence."])
        fixture.transport.append(" Final remainder")
        fixture.transport.finish()
        try await wait { fixture.shell.chatsStore.chats.first?.messages.last?.state == .completed }
        fixture.playback.finish()
        try await wait { fixture.playback.isPlaying }
        #expect(await fixture.client.texts() == ["First sentence.", " Second sentence.", " Final remainder"])
        fixture.playback.finish()
        try await wait { fixture.audio.status == .idle }
        #expect(await fixture.client.texts().joined() == "First sentence. Second sentence. Final remainder")
        try await waitBudget(fixture.budget)
    }

    /// One next request runs during current playback; pause gates chunk transitions and Stop clears both playback and lookahead leases.
    @Test func lookaheadOverlapsPlaybackAndPauseRetainsPosition() async throws {
        let fixture = Fixture()
        defer { fixture.shell.endSessionOnce() }
        let id = fixture.shell.newChat()
        let message = UUID()
        let provider = fixture.shell.settingsStore.committed.audioProviders.first!
        fixture.audio.speak(text: "One. Two. Three.", chatID: id, messageID: message, provider: provider, networkingEnabled: true)
        try await wait { fixture.playback.isPlaying }
        for _ in 0..<300 {
            if await fixture.client.texts().count == 2 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await fixture.client.texts() == ["One.", " Two."])
        #expect(fixture.audio.isSpeakingMessage(chatID: id, messageID: message))
        #expect(!fixture.audio.isSpeakingMessage(chatID: id, messageID: UUID()))
        fixture.audio.toggleSpeechPause(chatID: id, messageID: message)
        #expect(fixture.audio.isSpeechPaused)
        #expect(fixture.playback.pauseCount == 1)
        fixture.shell.openSettings()
        #expect(fixture.audio.isSpeechPaused)
        // Simulate a completion racing with Pause: the prepared next chunk must still wait.
        fixture.playback.finish()
        try await Task.sleep(for: .milliseconds(100))
        #expect(!fixture.playback.isPlaying)
        fixture.audio.toggleSpeechPause(chatID: id, messageID: message)
        try await wait { fixture.playback.isPlaying }
        #expect(fixture.playback.resumeCount == 1)
        fixture.audio.toggleSpeechPause(chatID: id, messageID: message)
        fixture.shell.stopAudio(chatID: id)
        #expect(!fixture.audio.isSpeechPaused)
        #expect(!fixture.audio.isSpeakingMessage(chatID: id, messageID: message))
        try await waitBudget(fixture.budget)
    }

    /// A low session allowance falls back to serial requests instead of rejecting speech solely because of lookahead.
    @Test func lookaheadFallsBackWhenPlaybackOwnsBudget() async throws {
        let fixture = Fixture()
        defer { fixture.shell.endSessionOnce() }
        fixture.budget.setLimit(bytes: 100 * 1024 * 1024)
        let id = fixture.shell.newChat()
        fixture.budget.setLimit(bytes: 100 * 1024 * 1024)
        fixture.audio.speak(text: "One. Two.", chatID: id, messageID: UUID(),
            provider: fixture.shell.settingsStore.committed.audioProviders.first!, networkingEnabled: true)
        try await wait { fixture.playback.isPlaying }
        try await Task.sleep(for: .milliseconds(100))
        #expect(await fixture.client.texts() == ["One."])
        fixture.playback.finish()
        try await wait { fixture.playback.isPlaying }
        #expect(await fixture.client.texts() == ["One.", " Two."])
        fixture.playback.finish()
        try await wait { fixture.audio.status == .idle }
        try await waitBudget(fixture.budget)
    }

    /// Audio Stop retires the follower without canceling generation or speaking later chunks.
    @Test func stopWhileWaitingDiscardsLateSpeechOnly() async throws {
        let fixture = Fixture()
        defer { fixture.shell.endSessionOnce() }
        let id = fixture.shell.newChat()
        fixture.shell.chatsStore.updateDraft(chatID: id) { $0.text = "Synthetic waiting reply" }
        #expect(fixture.shell.send(chatID: id) == .started)
        try await wait { fixture.transport.handle != nil }
        fixture.transport.append("First sentence.")
        try await wait { fixture.shell.chatsStore.chats.first?.messages.last?.answerText == "First sentence." }
        let target = try #require(fixture.shell.chatsStore.chats.first?.messages.last?.id)
        fixture.shell.speakAnswer(chatID: id, messageID: target)
        try await wait { fixture.playback.isPlaying }
        fixture.playback.finish()
        try await wait {
            if case .waitingForAssistant = fixture.audio.status { return true }
            return false
        }
        fixture.shell.stopAudio(chatID: id)
        fixture.transport.append(" Late sentence.")
        fixture.transport.finish()
        try await wait { fixture.shell.chatsStore.chats.first?.messages.last?.state == .completed }
        #expect(fixture.audio.status == .idle)
        #expect(await fixture.client.texts() == ["First sentence."])
        try await waitBudget(fixture.budget)
    }

    /// A completed reply larger than one cursor page retains every Unicode scalar and drains thoughts before the answer.
    @Test func boundedCursorPreservesUnicodeAndSourceOrder() throws {
        var cursor = VoiceFeedTextCursor()
        let thought = String(repeating: "🦋界", count: 50)
        let answer = String(repeating: "café 🐈", count: 50)
        var all: [VoiceFeedDelta] = []
        for _ in 0..<300 {
            let deltas = try cursor.collect(from: [.thought(thought), .answer(answer)], maximumDeltaBytes: 8)
            if deltas.isEmpty { break }
            #expect(deltas.allSatisfy { $0.text.utf8.count <= 8 })
            all += deltas
        }
        #expect(all.filter { $0.source == .thought }.map(\.text).joined() == thought)
        #expect(all.filter { $0.source == .answer }.map(\.text).joined() == answer)
        let sources = all.map(\.source)
        if let firstAnswer = sources.firstIndex(of: .answer) { #expect(!sources[firstAnswer...].contains(.thought)) }
    }

    /// Bounds scheduling waits without blocking the MainActor or requesting a microphone.
    private func wait(line: UInt = #line, _ condition: @MainActor () -> Bool) async throws {
        for _ in 0..<300 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw LiveSpeakFailure.waitingAt(line)
    }

    /// Requires all audio/network leases to settle after normal completion or explicit Stop.
    private func waitBudget(_ budget: MemoryBudget) async throws {
        for _ in 0..<300 {
            if await budget.reservedBytes == 0 { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw LiveSpeakFailure.timedOut
    }
}

/// Composes a real shell/coordinator around controlled chat and audio seams without disk access.
@MainActor private final class Fixture {
    let budget = MemoryBudget()
    let transport = LiveSpeakTransport()
    let client = LiveSpeakClient()
    let playback = LiveSpeakPlayback()
    let audio: AudioController
    let shell: AppShellModel
    /// Supplies one valid TTS profile and a held player; no capture workflow is started.
    init() {
        var settings = LocalProviderPresets.settings
        var tts = AudioProviderConfig(kind: .tts)
        tts.baseURL = "https://speech.example.invalid/v1"
        tts.modelID = "synthetic-tts"
        tts.voice = "F1"
        tts.speed = 1.01
        tts.sentencesPerChunk = 1
        settings.audioProviders = [tts]
        audio = AudioController(client: client, playback: playback, budget: budget)
        shell = AppShellModel(repository: LiveSpeakRepository(), transport: transport, budget: budget,
            pasteboardOwner: nil, initialSettings: settings, audioController: audio)
    }
}

/// A fixed test scheduling failure, without private text or endpoint details.
private enum LiveSpeakFailure: Error { case timedOut; case waitingAt(UInt) }

/// Records synthesis input without producing physical sound or using a network service.
private actor LiveSpeakClient: AudioProviderServing {
    private var requests: [String] = []
    /// Returns bounded placeholder bytes accepted only by the held playback seam.
    func synthesize(text: String, provider: AudioProviderConfig) async throws -> Data { requests.append(text); return Data([1]) }
    /// A transcription call would violate this no-microphone test.
    func transcribe(wav: Data, provider: AudioProviderConfig) async throws -> String { throw LiveSpeakFailure.timedOut }
    /// Returns ordered synthesis inputs for exact source-text assertions.
    func texts() -> [String] { requests }
}

/// Suspends each playback until the test allows generation/read-along to advance.
@MainActor private final class LiveSpeakPlayback: AudioPlaybackManaging {
    private var waiter: CheckedContinuation<Void, any Error>?
    private(set) var stopCount = 0
    private(set) var pauseCount = 0
    private(set) var resumeCount = 0
    /// Records decoder pause without completing the current playback waiter.
    func pause() { pauseCount += 1 }
    /// Records decoder resume; the held playback remains controlled by the fixture.
    func resume() { resumeCount += 1 }
    var isPlaying: Bool { waiter != nil }
    /// Holds one bounded generated chunk without decoding fixture noise.
    func play(data: Data) async throws { try await withCheckedThrowingContinuation { waiter = $0 } }
    /// Completes one chunk and permits the follower to request its next source suffix.
    func finish() { let current = waiter; waiter = nil; current?.resume() }
    /// Counts explicit cancellation and retires the waiter exactly once.
    func stop() { stopCount += 1; let current = waiter; waiter = nil; current?.resume(throwing: CancellationError()) }
}

/// Owns one chat event stream; callers control response timing and completion.
private final class LiveSpeakTransport: StreamTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: LiveSpeakHandle?
    var handle: LiveSpeakHandle? { lock.lock(); defer { lock.unlock() }; return stored }
    /// Admits a single chat request and emits successful headers without a body yet.
    func start(_ request: StreamRequest) -> any StreamHandle {
        let next = LiveSpeakHandle()
        lock.lock(); stored = next; lock.unlock()
        next.continuation.yield(.headers(status: 200, headers: [:]))
        return next
    }
    /// Appends one valid JSON-escaped SSE delta while preserving production chunk parsing.
    func append(_ text: String) {
        let object: [String: Any] = ["choices": [["index": 0, "delta": ["content": text]]]]
        let data = try! JSONSerialization.data(withJSONObject: object)
        handle?.continuation.yield(.bytes(Data("data: ".utf8) + data + Data("\n\n".utf8)))
    }
    /// Emits native thought text through the production SSE classifier.
    func appendThought(_ text: String) {
        let object: [String: Any] = ["choices": [["index": 0, "delta": ["reasoning_content": text]]]]
        let data = try! JSONSerialization.data(withJSONObject: object)
        handle?.continuation.yield(.bytes(Data("data: ".utf8) + data + Data("\n\n".utf8)))
    }
    /// Completes the stream with the ordinary provider terminal and EOF events.
    func finish() {
        handle?.continuation.yield(.bytes(Data("data: {\"choices\":[{\"index\":0,\"delta\":{},\"finish_reason\":\"stop\"}]}\n\ndata: [DONE]\n\n".utf8)))
        handle?.continuation.yield(.eof)
        handle?.continuation.finish()
    }
}

/// Installs one event continuation synchronously, with no external I/O resources.
private final class LiveSpeakHandle: StreamHandle, @unchecked Sendable {
    let events: AsyncThrowingStream<StreamEvent, any Error>
    let continuation: AsyncThrowingStream<StreamEvent, any Error>.Continuation
    /// Makes the stream available before a coordinator consumes it.
    init() { var installed: AsyncThrowingStream<StreamEvent, any Error>.Continuation!; events = AsyncThrowingStream { installed = $0 }; continuation = installed }
    /// Ends the source when its owning request is canceled.
    func cancel() { continuation.finish(throwing: CancellationError()) }
}

/// Accepts only in-memory settings operations; never opens a real application home.
private final class LiveSpeakRepository: ConfigRepository, @unchecked Sendable {
    /// Keeps the injected initial settings instead of loading a host config.
    func load() -> ConfigLoadState { .absent }
    /// Has no disk boundary in this fixture.
    func save(_ settings: AppSettings) async throws {}
    /// Has no persisted defaults to replace.
    func resetToDefaults() async throws {}
    /// Has no temporary files to remove.
    func cleanStaleTempFiles() {}
}
