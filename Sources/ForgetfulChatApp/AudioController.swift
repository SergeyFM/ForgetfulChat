// AudioController.swift — owns microphone capture, audio playback and voice-turn lifecycle.
// Audio stays in memory and every provider request uses the selected bounded audio profile.
import AVFoundation
import Combine
import ForgetfulChat
import Foundation

/// Identifies a user-requested microphone workflow.
enum AudioCaptureIntent: Sendable, Equatable {
    /// Records until the user finishes Dictate or the hard recording limit is reached.
    case dictate
    /// Records one Voice Mode utterance and uses silence to detect its end.
    case voiceMode
}

/// Visible lifecycle of the single session-wide audio operation.
enum AudioControllerStatus: Sendable, Equatable {
    /// No recording, provider request or playback is active.
    case idle
    /// The OS is asking for microphone access before capture begins.
    case requestingMicrophone(UUID, AudioCaptureIntent)
    /// Dictate is recording an utterance for the supplied chat.
    case recordingDictation(UUID)
    /// Voice Mode is recording an utterance for the supplied chat.
    case recordingVoiceMode(UUID)
    /// Voice Mode remains active with its microphone explicitly muted.
    case mutedVoiceMode(UUID)
    /// A captured utterance is being transcribed.
    case transcribing(UUID, AudioCaptureIntent)
    /// Voice Mode is waiting for its newly submitted chat answer.
    case waitingForAssistant(UUID, UUID)
    /// A speech request is generating compressed audio bytes for one transcript block.
    case synthesizing(UUID, UUID?)
    /// One assistant text block or voice-mode answer is playing.
    case speaking(UUID, UUID?)
    /// A sanitized, visible audio failure for the owning chat.
    case failed(UUID?, String)

    /// Returns the chat owning this operation, when one exists.
    var chatID: UUID? {
        switch self {
        case .idle: return nil
        case .requestingMicrophone(let id, _), .recordingDictation(let id), .recordingVoiceMode(let id), .mutedVoiceMode(let id),
             .transcribing(let id, _), .waitingForAssistant(let id, _), .synthesizing(let id, _),
             .speaking(let id, _): return id
        case .failed(let id, _): return id
        }
    }

    /// Returns the failure shown inline beside the audio controls.
    var failureMessage: String? {
        if case .failed(_, let message) = self { message } else { nil }
    }
}

/// Separates the audio controller from network implementation for deterministic lifecycle tests.
protocol AudioProviderServing: Sendable {
    /// Synthesizes bounded text to compressed audio bytes.
    func synthesize(text: String, provider: AudioProviderConfig) async throws -> Data
    /// Transcribes one bounded mono PCM16 WAV buffer.
    func transcribe(wav: Data, provider: AudioProviderConfig) async throws -> String
}

extension AudioProviderClient: AudioProviderServing {}

/// Names the transcript channel that produced one ordered TTS segment.
enum AudioSpeechSource: Sendable, Equatable {
    /// Assistant reasoning text, included only when the chat's session toggle is enabled.
    case thought
    /// Assistant answer text or an explicitly selected transcript excerpt.
    case answer
    /// Exact text selected by the user, independent of thought-voicing preferences.
    case selection
}

/// One bounded text segment that can be synthesized without retaining the full response in the audio queue.
struct AudioSpeechChunk: Sendable, Equatable {
    /// Chat that owns this utterance.
    let chatID: UUID
    /// Source message identity, or a fresh local token for selected text.
    let messageID: UUID
    /// Thought, answer or explicit selection source.
    let source: AudioSpeechSource
    /// Exact source substring assigned to this TTS request.
    let text: String
}

/// One exact source string passed into a manual multi-channel speech request.
struct AudioSpeechText: Sendable {
    /// Thought, answer or explicit selection source.
    let source: AudioSpeechSource
    /// Exact text preserved from the owning transcript or selection.
    let text: String
}

/// Streams one ordered source delta into the bounded Voice Mode speech queue.
typealias AudioVoiceTextEmitter = @MainActor (AudioSpeechSource, String) async throws -> Void

/// Waits for one exact admitted user/assistant receipt while emitting incremental assistant text.
typealias AudioVoiceAssistantFeed = @MainActor (
    UUID, TextSubmissionReceipt, UUID, AudioVoiceTextEmitter
) async throws -> Bool

/// One event consumed by the Voice Mode playback supervisor.
private enum AudioVoiceEvent: Sendable {
    /// A bounded TTS text segment became ready while capture may still be active.
    case speech(AudioSpeechChunk)
    /// One microphone capture reached silence, an explicit finish or its hard duration limit.
    case captureCompleted(UUID, Result<String?, any Error>)
    /// One awaited assistant receipt failed and should stop Voice Mode visibly.
    case assistantFailure(String)
}

/// Bounded producer/consumer channel for Voice Mode speech events with byte backpressure.
private actor AudioVoiceEventMailbox {
    private static let maximumSpeechBacklogBytes = 64 * 1024
    private var events: [AudioVoiceEvent] = []
    private var queuedSpeechBytes = 0
    private var reader: (UUID, CheckedContinuation<AudioVoiceEvent?, Never>)?
    /// One serial assistant feed producer may wait for capacity; Stop closes it and resumes it exactly once.
    private var spaceWaiter: (AudioSpeechChunk, CheckedContinuation<Bool, Never>)?
    private var thoughtVoicingChats: Set<UUID> = []
    private var retiredMessageIDs: Set<UUID> = []
    private var captureResults: [UUID: Result<String?, any Error>] = [:]
    private var captureWaiters: [UUID: CheckedContinuation<Result<String?, any Error>, Never>] = [:]
    private var closed = false

    /// Adds a text segment and suspends its producer when the bounded backlog is full.
    func enqueueSpeech(_ chunk: AudioSpeechChunk) async throws {
        let byteCount = chunk.text.utf8.count
        guard byteCount <= Self.maximumSpeechBacklogBytes else { throw AudioOperationFailure.speechBacklogExceeded }
        if retiredMessageIDs.contains(chunk.messageID) { return }
        if chunk.source == .thought && !thoughtVoicingChats.contains(chunk.chatID) { return }
        while !closed && queuedSpeechBytes + byteCount > Self.maximumSpeechBacklogBytes {
            let resumed = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                spaceWaiter = (chunk, continuation)
            }
            if !resumed {
                if retiredMessageIDs.contains(chunk.messageID) { return }
                if chunk.source == .thought && !thoughtVoicingChats.contains(chunk.chatID) { return }
                throw CancellationError()
            }
            try Task.checkCancellation()
        }
        guard !closed else { throw CancellationError() }
        if retiredMessageIDs.contains(chunk.messageID) { return }
        if chunk.source == .thought && !thoughtVoicingChats.contains(chunk.chatID) { return }
        deliverOrQueue(.speech(chunk), speechBytes: byteCount)
    }

    /// Delivers a small control event without waiting behind the bounded text producer.
    func enqueueControl(_ event: AudioVoiceEvent, priority: Bool = false) {
        guard !closed else { return }
        if let reader {
            self.reader = nil
            reader.1.resume(returning: event)
        } else if priority {
            events.insert(event, at: 0)
        } else {
            events.append(event)
        }
    }

    /// Publishes one capture result for either the supervisor event loop or a speech preemption waiter.
    func publishCapture(id: UUID, result: Result<String?, any Error>) {
        guard !closed else { return }
        if let waiter = captureWaiters.removeValue(forKey: id) {
            waiter.resume(returning: result)
        } else {
            captureResults[id] = result
        }
    }

    /// Waits for a capture that the supervisor has explicitly finished before starting playback.
    func waitForCapture(id: UUID) async -> Result<String?, any Error> {
        if let result = captureResults.removeValue(forKey: id) { return result }
        if closed { return .failure(CancellationError()) }
        return await withCheckedContinuation { (continuation: CheckedContinuation<Result<String?, any Error>, Never>) in
            if let result = captureResults.removeValue(forKey: id) { continuation.resume(returning: result) }
            else if closed { continuation.resume(returning: .failure(CancellationError())) }
            else { captureWaiters[id] = continuation }
        }
    }

    /// Waits for the next event, removing queued speech bytes and releasing a blocked producer.
    func next() async -> AudioVoiceEvent? {
        if let event = popFirst() { return event }
        guard !closed else { return nil }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<AudioVoiceEvent?, Never>) in
                if Task.isCancelled { continuation.resume(returning: nil) }
                else if let event = popFirst() { continuation.resume(returning: event) }
                else if closed { continuation.resume(returning: nil) }
                else { reader = (id, continuation) }
            }
        } onCancel: {
            Task { await self.cancelReader(id: id) }
        }
    }

    /// Removes pending thought segments after the user disables automatic thought voicing.
    func setThoughtVoicing(_ enabled: Bool, chatID: UUID) {
        if enabled {
            thoughtVoicingChats.insert(chatID)
            return
        }
        thoughtVoicingChats.remove(chatID)
        let previousBytes = queuedSpeechBytes
        events.removeAll { event in
            if case .speech(let chunk) = event { return chunk.chatID == chatID && chunk.source == .thought }
            return false
        }
        queuedSpeechBytes = events.reduce(into: 0) { total, event in
            if case .speech(let chunk) = event { total += chunk.text.utf8.count }
        }
        if let spaceWaiter, spaceWaiter.0.chatID == chatID, spaceWaiter.0.source == .thought {
            self.spaceWaiter = nil
            spaceWaiter.1.resume(returning: false)
        }
        if queuedSpeechBytes < previousBytes { wakeSpaceWaiterIfPossible() }
    }

    /// Removes pending audio for a deleted or retired assistant message without disturbing later receipts.
    func discardSpeech(chatID: UUID, messageID: UUID) {
        retiredMessageIDs.insert(messageID)
        let previousBytes = queuedSpeechBytes
        events.removeAll { event in
            if case .speech(let chunk) = event {
                return chunk.chatID == chatID && chunk.messageID == messageID
            }
            return false
        }
        queuedSpeechBytes = events.reduce(into: 0) { total, event in
            if case .speech(let chunk) = event { total += chunk.text.utf8.count }
        }
        if let spaceWaiter,
           spaceWaiter.0.chatID == chatID, spaceWaiter.0.messageID == messageID {
            self.spaceWaiter = nil
            spaceWaiter.1.resume(returning: false)
        }
        if queuedSpeechBytes < previousBytes { wakeSpaceWaiterIfPossible() }
    }

    /// Releases the short-lived tombstone after the assistant feed has observed a deleted source receipt.
    func finishRetiringSpeech(messageID: UUID) {
        retiredMessageIDs.remove(messageID)
    }

    /// Closes the channel and wakes both its reader and any producer waiting for capacity.
    func close() {
        guard !closed else { return }
        closed = true
        events.removeAll(keepingCapacity: false)
        queuedSpeechBytes = 0
        if let reader { self.reader = nil; reader.1.resume(returning: nil) }
        if let spaceWaiter { self.spaceWaiter = nil; spaceWaiter.1.resume(returning: false) }
        for waiter in captureWaiters.values { waiter.resume(returning: .failure(CancellationError())) }
        captureWaiters.removeAll()
        captureResults.removeAll()
    }

    /// Delivers directly to a suspended reader or appends the event with its speech-byte accounting.
    private func deliverOrQueue(_ event: AudioVoiceEvent, speechBytes: Int) {
        if let reader {
            self.reader = nil
            reader.1.resume(returning: event)
        } else {
            events.append(event)
            queuedSpeechBytes += speechBytes
        }
    }

    /// Removes one FIFO event and updates the byte backpressure ledger.
    private func popFirst() -> AudioVoiceEvent? {
        guard !events.isEmpty else { return nil }
        let event = events.removeFirst()
        if case .speech(let chunk) = event {
            queuedSpeechBytes -= chunk.text.utf8.count
            wakeSpaceWaiterIfPossible()
        }
        return event
    }

    /// Resumes one writer only after enough queued speech bytes have been consumed.
    private func wakeSpaceWaiterIfPossible() {
        guard let spaceWaiter,
              queuedSpeechBytes + spaceWaiter.0.text.utf8.count <= Self.maximumSpeechBacklogBytes else { return }
        self.spaceWaiter = nil
        spaceWaiter.1.resume(returning: true)
    }

    /// Removes only the reader belonging to a canceled race branch.
    private func cancelReader(id: UUID) {
        guard let reader, reader.0 == id else { return }
        self.reader = nil
        reader.1.resume(returning: nil)
    }
}

/// Main-actor FIFO for user submissions whose exact answers Voice Mode must read.
@MainActor
private final class AudioVoiceReceiptMailbox {
    private let maximumPending = ChatsStore.maximumQueuedSubmissions + 1
    private var receipts: [TextSubmissionReceipt] = []
    private var waiter: CheckedContinuation<TextSubmissionReceipt?, Never>?
    private var closed = false

    /// Adds one admitted chat receipt without dropping its source message identity.
    func enqueue(_ receipt: TextSubmissionReceipt) -> Bool {
        guard !closed, receipt.userMessageID != nil, receipt.assistantMessageID != nil,
              receipt.result == .started || receipt.result == .queued else { return false }
        if let waiter { self.waiter = nil; waiter.resume(returning: receipt); return true }
        guard receipts.count < maximumPending else { return false }
        receipts.append(receipt)
        return true
    }

    /// Returns the next admitted receipt or waits until one arrives or Voice Mode closes.
    func next() async -> TextSubmissionReceipt? {
        if !receipts.isEmpty { return receipts.removeFirst() }
        guard !closed else { return nil }
        return await withCheckedContinuation { (continuation: CheckedContinuation<TextSubmissionReceipt?, Never>) in
            if !receipts.isEmpty { continuation.resume(returning: receipts.removeFirst()) }
            else if closed { continuation.resume(returning: nil) }
            else { waiter = continuation }
        }
    }

    /// Closes the turn queue without canceling any already admitted chat operation.
    func close() {
        closed = true
        receipts.removeAll(keepingCapacity: false)
        if let waiter { self.waiter = nil; waiter.resume(returning: nil) }
    }
}

/// Incrementally segments exact text at sentence, paragraph or bounded grapheme-safe boundaries.
@MainActor
final class AudioSpeechSegmenter {
    private let maximumBytes: Int
    private var source: AudioSpeechSource?
    private var buffer = ""
    private let sentencesPerChunk: Int
    private var sentenceCount = 0
    private var emitFirstSentence: Bool

    /// Chooses a bounded text request size that shortens chunks for slower speech rates.
    init(speed: Double, sentencesPerChunk: Int = 1, emitFirstSentence: Bool = false) {
        self.sentencesPerChunk = min(8, max(1, sentencesPerChunk))
        self.emitFirstSentence = emitFirstSentence
        let normalized = AudioLimits.speedRange.contains(speed) ? speed : 1
        maximumBytes = min(4_096, max(256, Int((1_024 * normalized).rounded())))
    }

    /// Appends one source delta and awaits each bounded chunk before retaining more segmented text.
    func append(
        _ text: String,
        source nextSource: AudioSpeechSource,
        emit: @MainActor (AudioSpeechSource, String) async throws -> Void
    ) async throws {
        if let source, source != nextSource, !buffer.isEmpty {
            try await emit(source, buffer)
            buffer = ""
            sentenceCount = 0
        }
        source = nextSource
        for character in text {
            buffer.append(character)
            if Self.isNaturalBoundary(character) { sentenceCount += 1 }
            if character == "\n" || (Self.isNaturalBoundary(character) && (emitFirstSentence || sentenceCount >= sentencesPerChunk)) || buffer.utf8.count >= maximumBytes {
                guard !buffer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                try await emit(nextSource, buffer)
                buffer = ""
                sentenceCount = 0
                emitFirstSentence = false
            }
        }
    }

    /// Flushes the exact final remainder after the assistant turn or whole-answer request completes.
    func finish(emit: @MainActor (AudioSpeechSource, String) async throws -> Void) async throws {
        guard !buffer.isEmpty, let source else { return }
        let remainder = buffer
        buffer = ""
        sentenceCount = 0
        guard !remainder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        try await emit(source, remainder)
    }

    /// Drops only the unqueued thought remainder after the user disables automatic thought voicing.
    func discardThoughtRemainder() {
        if source == .thought { buffer = ""; sentenceCount = 0 }
    }

    /// Recognizes sentence endings and paragraph breaks while retaining their original punctuation.
    private static func isNaturalBoundary(_ character: Character) -> Bool {
        if character == "\n" { return true }
        return character.unicodeScalars.contains { ".!?。！？".unicodeScalars.contains($0) }
    }
}

/// Captures one bounded utterance and supports explicit finish or cancellation.
@MainActor
protocol AudioCaptureManaging: AnyObject {
    /// Starts capture and returns its WAV after silence, explicit finish or the hard limit.
    func record(
        intent: AudioCaptureIntent,
        onStarted: @escaping @MainActor () -> Void
    ) async throws -> AudioCapturedAudio
    /// Configures the next Voice Mode capture; active buffers retain their original delay.
    func setVoiceSilenceSeconds(_ seconds: Double)
    /// Completes the current utterance and returns its captured samples.
    func finish()
    /// Cancels capture and releases its buffer without returning audio.
    func cancel()
}

/// Test capture seams may ignore native endpoint timing unless a test inspects it explicitly.
extension AudioCaptureManaging {
    /// Keeps existing synthetic capture implementations independent of native audio timing.
    func setVoiceSilenceSeconds(_ seconds: Double) {}
}

/// One completed capture buffer, where silence is represented without fabricating a WAV for STT.
struct AudioCapturedAudio: Sendable {
    /// Bounded PCM16 WAV bytes, absent when the endpoint contained no detected speech.
    let wav: Data?
    /// Whether the real-time level detector crossed its speech threshold before finish.
    let speechDetected: Bool

    /// Creates a result that marks a captured WAV as containing detected speech.
    static func speech(_ wav: Data) -> Self { Self(wav: wav, speechDetected: true) }

    /// Creates a silent endpoint that must not be uploaded or interpreted by Whisper.
    static let silence = Self(wav: nil, speechDetected: false)
}

/// Supplies microphone authorization state and the system's asynchronous permission callback.
@MainActor
protocol MicrophoneAuthorizationManaging: AnyObject {
    /// Returns the current macOS microphone authorization state.
    func authorizationStatus() -> AVAuthorizationStatus
    /// Requests access without blocking the app while the operating system presents its prompt.
    func requestAccess(completion: @escaping @Sendable (Bool) -> Void)
}

/// Uses AVCaptureDevice for the user-triggered microphone permission request.
@MainActor
private final class SystemMicrophoneAuthorizationManager: MicrophoneAuthorizationManaging {
    /// Reads the current system permission for audio capture.
    func authorizationStatus() -> AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .audio)
    }

    /// Starts macOS's permission flow and returns when the user responds.
    func requestAccess(completion: @escaping @Sendable (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio, completionHandler: completion)
    }
}

/// Plays one compressed audio response through AVAudioPlayer.
@MainActor
protocol AudioPlaybackManaging: AnyObject {
    /// Validates decoded metadata, then plays until completion or cancellation.
    func play(data: Data) async throws
    /// Pauses the current decoder without completing its waiter or losing its position.
    func pause()
    /// Continues the current decoder from its paused position.
    func resume()
    /// Stops the active player and resumes its waiter once.
    func stop()
}

/// Allows non-playing test seams to ignore native pause while the controller still gates subsequent chunks.
extension AudioPlaybackManaging {
    /// A silent playback seam has no decoder to pause.
    func pause() {}
    /// A silent playback seam has no decoder to resume.
    func resume() {}
}

/// Safe capture failures that can be shown without provider or OS payload details.
enum AudioCaptureFailure: Error, Sendable {
    /// The user or OS denied microphone access.
    case permissionDenied
    /// No usable audio input is available.
    case inputUnavailable
    /// The active device format cannot be represented by the bounded WAV encoder.
    case unsupportedFormat
    /// The capture service already owns another recording.
    case alreadyRecording
    /// The captured audio exceeded its encoded WAV limit.
    case audioTooLarge
}

/// Safe playback failures for unsupported, oversized or unplayable provider audio.
enum AudioPlaybackFailure: Error, Sendable {
    /// Provider bytes did not decode as supported audio.
    case invalidAudio
    /// Duration, sample rate, channel count or decoded PCM exceeds the playback policy.
    case playbackLimit
    /// AVAudioPlayer could not start or finish playback.
    case playbackFailed
}

/// Coordinates bounded capture, provider work, playback, per-chat audio choices and cancellation.
@MainActor
final class AudioController: ObservableObject {
    /// Current state rendered by the chat composer and transcript controls.
    @Published private(set) var status: AudioControllerStatus = .idle

    /// Holds only session-local provider IDs for one chat's audio overrides.
    private struct ChatSelection {
        /// Session-only TTS override, falling back to Settings only when absent.
        var ttsProviderID: UUID?
        /// Session-only STT override, falling back to Settings only when absent.
        var sttProviderID: UUID?
        /// Voice overrides remain local to each provider and chat until the session ends.
        var voices: [UUID: VoiceChoice] = [:]
    }

    /// Captures the model and endpoint owning a session voice so profile edits cannot reuse another model's choice.
    private struct VoiceChoice {
        let modelID: String
        let baseURL: String
        let voice: String
    }

    private let client: any AudioProviderServing
    private let capture: any AudioCaptureManaging
    private let playback: any AudioPlaybackManaging
    private let budget: MemoryBudget
    @Published private var selections: [UUID: ChatSelection] = [:]
    /// Session-only chats whose automatic Voice Mode and whole-answer playback includes thought text.
    @Published private var savedThoughtVoicing = false
    /// Reading and Voice Mode speech can pause across synthesis, source waits and chunk transitions.
    @Published private(set) var isSpeechPaused = false
    /// Microphone mute is local to the active Voice Mode session and discards interrupted capture.
    @Published private(set) var isVoiceMuted = false
    private var voiceMuteRevision: UInt64 = 0
    private var operationTask: Task<Void, Never>?
    private var generation: UUID?
    private var voiceModeGeneration: UUID?
    private var activeMessageID: UUID?
    private var voiceReceiptMailbox: AudioVoiceReceiptMailbox?
    private var voiceEventMailbox: AudioVoiceEventMailbox?
    private var voiceAnswerTask: Task<Void, Never>?
    private var voiceCaptureTask: Task<String?, any Error>?
    private var voiceCaptureID: UUID?
    /// Remembers speech preemption even while microphone authorization/startup is pending.
    private var voiceCaptureFinishRequested: UUID?

    /// Creates one session controller with injectable services and shared memory accounting.
    init(
        client: any AudioProviderServing = AudioProviderClient(),
        capture: (any AudioCaptureManaging)? = nil,
        playback: (any AudioPlaybackManaging)? = nil,
        budget: MemoryBudget = MemoryBudget()
    ) {
        self.client = client
        self.capture = capture ?? NativeAudioCaptureService()
        self.playback = playback ?? NativeAudioPlaybackService()
        self.budget = budget
    }

    /// Returns the explicit chat override, or the saved profile ID when no override exists.
    func selectedProviderID(kind: AudioProviderKind, chatID: UUID, settings: AppSettings) -> UUID? {
        let selection = selections[chatID]
        switch kind {
        case .tts: return selection?.ttsProviderID ?? settings.resolvedTTSProvider?.id
        case .stt: return selection?.sttProviderID ?? settings.resolvedSTTProvider?.id
        }
    }

    /// Returns the selected provider without replacing an invalid explicit chat override.
    func selectedProvider(kind: AudioProviderKind, chatID: UUID, settings: AppSettings) -> AudioProviderConfig? {
        guard let id = selectedProviderID(kind: kind, chatID: chatID, settings: settings) else { return nil }
        guard var provider = settings.audioProviders.first(where: { $0.id == id && $0.kind == kind }) else { return nil }
        if kind == .tts, let voice = overrideVoice(chatID: chatID, provider: provider) { provider.voice = voice }
        return provider
    }

    /// Returns only the session override so the picker can represent its Use Default row.
    func overrideProviderID(kind: AudioProviderKind, chatID: UUID) -> UUID? {
        switch kind {
        case .tts: return selections[chatID]?.ttsProviderID
        case .stt: return selections[chatID]?.sttProviderID
        }
    }

    /// Stages one session-only provider choice or clears it to use the saved default.
    func setProvider(id: UUID?, kind: AudioProviderKind, chatID: UUID, settings: AppSettings) {
        if let id, !settings.audioProviders.contains(where: { $0.id == id && $0.kind == kind }) { return }
        var selection = selections[chatID] ?? ChatSelection()
        switch kind {
        case .tts: selection.ttsProviderID = id
        case .stt: selection.sttProviderID = id
        }
        if selection.ttsProviderID == nil && selection.sttProviderID == nil && selection.voices.isEmpty { selections.removeValue(forKey: chatID) }
        else { selections[chatID] = selection }
    }

    /// Returns a valid chat voice choice, ignoring stale voices removed from the saved discovery list.
    func overrideVoice(chatID: UUID, provider: AudioProviderConfig) -> String? {
        guard provider.kind == .tts, let choice = selections[chatID]?.voices[provider.id],
              choice.modelID == provider.modelID, choice.baseURL == provider.baseURL,
              provider.availableVoices.contains(choice.voice) else { return nil }
        return choice.voice
    }

    /// Selects a discovered voice for future speech in this chat without editing Settings or active audio snapshots.
    func setVoice(_ voice: String?, chatID: UUID, provider: AudioProviderConfig) {
        guard provider.kind == .tts else { return }
        if let voice, !provider.availableVoices.contains(voice) { return }
        var selection = selections[chatID] ?? ChatSelection()
        selection.voices[provider.id] = voice.map { VoiceChoice(modelID: provider.modelID, baseURL: provider.baseURL, voice: $0) }
        if selection.ttsProviderID == nil && selection.sttProviderID == nil && selection.voices.isEmpty {
            selections.removeValue(forKey: chatID)
        } else { selections[chatID] = selection }
    }

    /// Reports the shared thought-voicing preference, initially answer-only.
    func voiceModeThoughtVoicingEnabled(chatID: UUID) -> Bool {
        savedThoughtVoicing
    }

    /// Changes automatic thought voicing and removes queued thought chunks when the option is turned off.
    func setVoiceModeThoughtVoicingEnabled(_ enabled: Bool, chatID: UUID) {
        savedThoughtVoicing = enabled
        guard let mailbox = voiceEventMailbox else { return }
        Task { await mailbox.setThoughtVoicing(enabled, chatID: chatID) }
    }

    /// Adds one explicit typed Send receipt to the current Voice Mode answer feed.
    func enqueueVoiceTurn(_ receipt: TextSubmissionReceipt) -> Bool {
        guard let chatID = status.chatID, isVoiceModeActive(chatID: chatID),
              let voiceReceiptMailbox else { return false }
        let added = voiceReceiptMailbox.enqueue(receipt)
        if !added {
            showFailure(chatID: chatID, message: "Voice Mode could not track the newly queued chat turn.")
        }
        return added
    }

    /// Reports whether Dictate currently owns the microphone for a chat.
    func isRecordingDictation(chatID: UUID) -> Bool {
        if case .recordingDictation(chatID) = status { return true }
        return false
    }

    /// Reports whether Dictate is waiting for the system microphone permission response.
    func isRequestingDictation(chatID: UUID) -> Bool {
        if case .requestingMicrophone(chatID, .dictate) = status { return true }
        return false
    }

    /// Reports whether a new workflow can start without displacing active audio work.
    var canStartWorkflow: Bool { mayStartWorkflow() }

    /// Reports whether the continuous Voice Mode loop is active for a chat.
    func isVoiceModeActive(chatID: UUID) -> Bool {
        generation != nil && generation == voiceModeGeneration && status.chatID == chatID
    }

    /// Confirms an async Voice Mode waiter still belongs to the current operation generation.
    func isCurrentVoiceMode(chatID: UUID, generation token: UUID) -> Bool {
        isVoiceModeActive(chatID: chatID) && generation == token
    }

    /// Reports whether a live capture, request, assistant wait or playback owns the supplied chat.
    func isBusy(chatID: UUID) -> Bool {
        guard status.chatID == chatID else { return false }
        if case .failed = status { return false }
        return status != .idle
    }

    /// Identifies the exact message owning reading or Voice Mode speech, including synthesis and source waiting.
    func isSpeakingMessage(chatID: UUID, messageID: UUID) -> Bool {
        generation != nil && status.chatID == chatID && activeMessageID == messageID
    }

    /// Reports whether speech can be paused, including Voice Mode source waits and synthesis.
    func canPauseSpeech(chatID: UUID) -> Bool {
        guard generation != nil, status.chatID == chatID else { return false }
        if isVoiceModeActive(chatID: chatID) { return true }
        switch status {
        case .speaking, .synthesizing, .waitingForAssistant: return true
        default: return false
        }
    }

    /// Toggles the active chat's speech without losing decoder position or stopping chat generation.
    func toggleSpeechPause(chatID: UUID) {
        guard canPauseSpeech(chatID: chatID) else { return }
        isSpeechPaused.toggle()
        if isSpeechPaused { playback.pause() } else { playback.resume() }
    }

    /// Routes message-local controls only to the speech operation currently owning that reply.
    func toggleSpeechPause(chatID: UUID, messageID: UUID) {
        guard isSpeakingMessage(chatID: chatID, messageID: messageID) else { return }
        toggleSpeechPause(chatID: chatID)
    }

    /// Mutes microphone input, cancels/discards the in-progress utterance and leaves admitted chat turns and speech intact.
    func toggleVoiceMute(chatID: UUID) {
        guard isVoiceModeActive(chatID: chatID) else { return }
        isVoiceMuted.toggle()
        if isVoiceMuted {
            let (revision, overflow) = voiceMuteRevision.addingReportingOverflow(1)
            precondition(!overflow, "Voice mute revision exhausted")
            voiceMuteRevision = revision
            voiceCaptureTask?.cancel()
            capture.cancel()
            switch status {
            case .recordingVoiceMode, .requestingMicrophone, .transcribing:
                status = .mutedVoiceMode(chatID)
            default: break
            }
        }
    }

    /// Keeps newly prepared audio from starting while explicit speech is paused; Stop cancels this bounded polling wait.
    private func waitForSpeechResume(_ token: UUID) async throws {
        while isSpeechPaused {
            try Task.checkCancellation()
            guard isCurrent(token) else { throw CancellationError() }
            try await Task.sleep(for: .milliseconds(50))
        }
        try Task.checkCancellation()
        guard isCurrent(token) else { throw CancellationError() }
    }

    /// Starts a Dictate capture and appends its result through the caller's current-draft callback.
    func startDictation(
        chatID: UUID,
        provider: AudioProviderConfig?,
        networkingEnabled: Bool,
        onTranscript: @escaping @MainActor (UUID, String) -> Void
    ) {
        guard mayStartWorkflow() else { return }
        guard networkingEnabled else { fail(chatID: chatID, message: "Audio requests are disabled while Settings are in recovery mode."); return }
        guard let provider, provider.kind == .stt, provider.validationIssues.isEmpty else {
            fail(chatID: chatID, message: "Choose a valid speech-to-text provider in Settings.")
            return
        }
        let token = begin(chatID: chatID, messageID: nil)
        status = .requestingMicrophone(chatID, .dictate)
        operationTask = Task { [weak self] in
            guard let self else { return }
            do {
                let transcript = try await captureAndTranscribe(
                    generation: token, chatID: chatID, intent: .dictate, provider: provider
                )
                try Task.checkCancellation()
                guard isCurrent(token) else { return }
                guard let transcript, !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw AudioOperationFailure.emptyTranscript
                }
                onTranscript(chatID, transcript)
                complete(token)
            } catch {
                failIfCurrent(token, chatID: chatID, error: error)
            }
        }
    }

    /// Starts concurrent listening, FIFO answer feeds and bounded sentence playback for Voice Mode.
    func startVoiceMode(
        chatID: UUID,
        sttProvider: AudioProviderConfig?,
        ttsProvider: AudioProviderConfig?,
        networkingEnabled: Bool,
        submitTranscript: @escaping @MainActor (UUID, String) -> TextSubmissionReceipt,
        awaitAssistant: @escaping AudioVoiceAssistantFeed
    ) {
        guard mayStartWorkflow() else { return }
        guard networkingEnabled else { fail(chatID: chatID, message: "Audio requests are disabled while Settings are in recovery mode."); return }
        guard let sttProvider, sttProvider.kind == .stt, sttProvider.validationIssues.isEmpty,
              let ttsProvider, ttsProvider.kind == .tts, ttsProvider.validationIssues.isEmpty else {
            fail(chatID: chatID, message: "Choose valid speech-to-text and text-to-speech providers in Settings.")
            return
        }
        let token = begin(chatID: chatID, messageID: nil)
        voiceModeGeneration = token
        let receipts = AudioVoiceReceiptMailbox()
        let events = AudioVoiceEventMailbox()
        voiceReceiptMailbox = receipts
        voiceEventMailbox = events
        status = .requestingMicrophone(chatID, .voiceMode)
        voiceAnswerTask = Task { [weak self] in
            await self?.consumeVoiceReceipts(
                token: token, chatID: chatID, ttsProvider: ttsProvider,
                receipts: receipts, events: events, awaitAssistant: awaitAssistant
            )
        }
        operationTask = Task { [weak self] in
            await self?.runVoiceMode(
                token: token, chatID: chatID, sttProvider: sttProvider, ttsProvider: ttsProvider,
                receipts: receipts, events: events, submitTranscript: submitTranscript
            )
        }
    }

    /// Synthesizes and plays one exact transcript block using the current chat's captured TTS profile.
    func speak(
        text: String,
        chatID: UUID,
        messageID: UUID,
        provider: AudioProviderConfig?,
        networkingEnabled: Bool
    ) {
        if status.chatID == chatID, generation != nil, !isVoiceModeActive(chatID: chatID) {
            stop(chatID: chatID)
        }
        guard mayStartWorkflow() else { return }
        guard networkingEnabled else { fail(chatID: chatID, message: "Audio requests are disabled while Settings are in recovery mode."); return }
        guard let provider, provider.kind == .tts, provider.validationIssues.isEmpty else {
            fail(chatID: chatID, message: "Choose a valid text-to-speech provider in Settings.")
            return
        }
        speakSegments(
            [AudioSpeechText(source: .answer, text: text)], chatID: chatID, messageID: messageID,
            provider: provider, networkingEnabled: networkingEnabled
        )
    }

    /// Speaks ordered thought/answer or selected-text segments using bounded chunking and adaptive playback splits.
    func speakSegments(
        _ segments: [AudioSpeechText],
        chatID: UUID,
        messageID: UUID,
        provider: AudioProviderConfig?,
        networkingEnabled: Bool
    ) {
        if status.chatID == chatID, generation != nil, !isVoiceModeActive(chatID: chatID) {
            stop(chatID: chatID)
        }
        guard mayStartWorkflow() else { return }
        guard networkingEnabled else { fail(chatID: chatID, message: "Audio requests are disabled while Settings are in recovery mode."); return }
        guard let provider, provider.kind == .tts, provider.validationIssues.isEmpty else {
            fail(chatID: chatID, message: "Choose a valid text-to-speech provider in Settings.")
            return
        }
        guard segments.contains(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return }
        let token = begin(chatID: chatID, messageID: messageID)
        status = .synthesizing(chatID, messageID)
        operationTask = Task { [weak self] in
            guard let self else { return }
            let sequence = SpeechLookahead(controller: self, provider: provider, chatID: chatID, messageID: messageID, token: token)
            do {
                let segmenter = AudioSpeechSegmenter(speed: provider.speed, sentencesPerChunk: provider.sentencesPerChunk)
                let emit: @MainActor (AudioSpeechSource, String) async throws -> Void = { [weak self] source, chunkText in
                    guard let self, isCurrent(token) else { throw CancellationError() }
                    if source == .thought && !voiceModeThoughtVoicingEnabled(chatID: chatID) { return }
                    try await sequence.enqueue(chunkText, source: source)
                }
                for segment in segments where !segment.text.isEmpty {
                    try Task.checkCancellation()
                    guard isCurrent(token) else { throw CancellationError() }
                    if segment.source == .thought && !voiceModeThoughtVoicingEnabled(chatID: chatID) {
                        segmenter.discardThoughtRemainder()
                        continue
                    }
                    try await segmenter.append(segment.text, source: segment.source, emit: emit)
                }
                try await segmenter.finish(emit: emit)
                try await sequence.drain()
                complete(token)
            } catch {
                await sequence.cancelAndDrain()
                failIfCurrent(token, chatID: chatID, error: error)
            }
        }
    }

    /// Starts explicit whole-reply speech from its beginning and waits for new source text without using a microphone.
    func speakFollowing(
        chatID: UUID, messageID: UUID, provider: AudioProviderConfig?, networkingEnabled: Bool,
        feed: @escaping @MainActor (UUID, AudioVoiceTextEmitter) async throws -> Void
    ) {
        if status.chatID == chatID, !isVoiceModeActive(chatID: chatID), generation != nil { stop(chatID: chatID) }
        guard mayStartWorkflow() else { return }
        guard networkingEnabled else { fail(chatID: chatID, message: "Audio requests are disabled while Settings are in recovery mode."); return }
        guard let provider, provider.kind == .tts, provider.validationIssues.isEmpty else {
            fail(chatID: chatID, message: "Choose a valid text-to-speech provider in Settings."); return
        }
        let token = begin(chatID: chatID, messageID: messageID)
        status = .waitingForAssistant(chatID, messageID)
        operationTask = Task { [weak self] in
            guard let self else { return }
            let sequence = SpeechLookahead(controller: self, provider: provider, chatID: chatID, messageID: messageID, token: token)
            do {
                let segmenter = AudioSpeechSegmenter(speed: provider.speed, sentencesPerChunk: provider.sentencesPerChunk, emitFirstSentence: true)
                let emit: AudioVoiceTextEmitter = { [weak self] source, text in
                    guard let self, isCurrent(token) else { throw CancellationError() }
                    if source == .thought && !voiceModeThoughtVoicingEnabled(chatID: chatID) {
                        segmenter.discardThoughtRemainder()
                        return
                    }
                    try await segmenter.append(text, source: source) { chunkSource, chunk in
                        if chunkSource == .thought && !self.voiceModeThoughtVoicingEnabled(chatID: chatID) { return }
                        try await sequence.enqueue(chunk, source: chunkSource)
                        guard self.isCurrent(token) else { throw CancellationError() }
                    }
                }
                try await feed(token, emit)
                guard isCurrent(token) else { throw CancellationError() }
                try await segmenter.finish { source, chunk in
                    if source == .thought && !self.voiceModeThoughtVoicingEnabled(chatID: chatID) { return }
                    try await sequence.enqueue(chunk, source: source)
                }
                try await sequence.drain()
                complete(token)
            } catch {
                await sequence.cancelAndDrain()
                failIfCurrent(token, chatID: chatID, error: error)
            }
        }
    }

    /// Rejects updates from stopped, deleted or replaced explicit speech followers.
    func isCurrentSpeech(chatID: UUID, messageID: UUID, generation token: UUID) -> Bool {
        isCurrent(token) && activeMessageID == messageID && status.chatID == chatID
    }

    /// Finishes the current utterance while leaving Dictate's transcription or Voice Mode turn active.
    func finishUtterance(chatID: UUID) {
        guard status.chatID == chatID else { return }
        switch status {
        case .requestingMicrophone(_, _), .recordingDictation, .recordingVoiceMode:
            capture.finish()
        default: break
        }
    }

    /// Stops an audio operation for one chat, canceling capture, transport work and playback idempotently.
    func stop(chatID: UUID) {
        guard status.chatID == chatID else { return }
        invalidateCurrent()
        status = .idle
    }

    /// Stops the active audio operation before chat navigation or session termination.
    func stopCurrent() {
        guard generation != nil || status != .idle else { return }
        invalidateCurrent()
        status = .idle
    }

    /// Stops audio when its owning transcript message is deleted.
    func stop(chatID: UUID, messageID: UUID) {
        guard status.chatID == chatID, activeMessageID == messageID else { return }
        stop(chatID: chatID)
    }

    /// Removes audio selections when their chat is deleted and optionally ends the full session.
    func removeChatSelection(chatID: UUID) {
        selections.removeValue(forKey: chatID)
        stop(chatID: chatID)
    }

    /// Discards all per-chat selection state after audio tasks have been stopped at session end.
    func endSession() {
        stopCurrent()
        selections.removeAll()
        savedThoughtVoicing = false
    }

    /// Starts a fresh generation after canceling any previous audio task and clearing its presentation state.
    private func begin(chatID: UUID, messageID: UUID?) -> UUID {
        if generation != nil || status != .idle { invalidateCurrent() }
        let token = UUID()
        generation = token
        voiceModeGeneration = nil
        activeMessageID = messageID
        status = .idle
        return token
    }

    /// Captures one WAV utterance, keeps its reservation until transcription finishes, and returns the transcript.
    private func captureAndTranscribe(
        generation token: UUID,
        chatID: UUID,
        intent: AudioCaptureIntent,
        provider: AudioProviderConfig,
        captureID: UUID? = nil
    ) async throws -> String? {
        let reservation: Reservation
        do {
            let capturePeak = Int64(AudioLimits.transcriptionAudioMaxBytes) * 2
            reservation = try await budget.reserveAudioOperation(bytes: capturePeak)
        } catch {
            throw AudioOperationFailure.memoryBudgetExceeded
        }
        var reservationReleased = false
        do {
            // Stop/failure can invalidate this capture while the budget actor admits it.
            // Never install a fresh recorder after cancellation already cleared its predecessor.
            try Task.checkCancellation()
            guard isCurrent(token) else { throw CancellationError() }
            capture.setVoiceSilenceSeconds(provider.voiceSilenceSeconds)
            let captured = try await capture.record(intent: intent) { [weak self] in
                guard let self, isCurrent(token),
                      captureID.map({ self.voiceCaptureID == $0 }) ?? true else { return }
                status = intent == .dictate ? .recordingDictation(chatID) : .recordingVoiceMode(chatID)
                if let captureID, voiceCaptureFinishRequested == captureID {
                    Task { @MainActor [weak self] in
                        guard let self, self.voiceCaptureID == captureID else { return }
                        self.capture.finish()
                    }
                }
            }
            try Task.checkCancellation()
            guard isCurrent(token) else { throw CancellationError() }
            guard !(intent == .voiceMode && isVoiceMuted), captured.speechDetected, var wav = captured.wav else {
                await budget.release(reservation)
                reservationReleased = true
                return nil
            }
            status = .transcribing(chatID, intent)
            let transcript = try await client.transcribe(wav: wav, provider: provider)
            wav.removeAll(keepingCapacity: false)
            await budget.release(reservation)
            reservationReleased = true
            try Task.checkCancellation()
            guard isCurrent(token) else { throw CancellationError() }
            return transcript
        } catch {
            if !reservationReleased { await budget.release(reservation) }
            throw error
        }
    }

    /// Runs one capture at a time, preempts it on speech output, and queues any detected partial utterance first.
    private func runVoiceMode(
        token: UUID,
        chatID: UUID,
        sttProvider: AudioProviderConfig,
        ttsProvider: AudioProviderConfig,
        receipts: AudioVoiceReceiptMailbox,
        events: AudioVoiceEventMailbox,
        submitTranscript: @escaping @MainActor (UUID, String) -> TextSubmissionReceipt
    ) async {
        var captureID = UUID()
        voiceCaptureTask = makeVoiceCaptureTask(
            id: captureID, token: token, chatID: chatID, provider: sttProvider, events: events
        )
        voiceCaptureID = captureID
        do {
            while isCurrent(token) {
                guard let event = await events.next() else {
                    guard isCurrent(token) else { return }
                    complete(token)
                    return
                }
                switch event {
                case .captureCompleted(let completedID, let result):
                    guard completedID == captureID else { continue }
                    _ = await events.waitForCapture(id: completedID)
                    voiceCaptureID = nil
                    voiceCaptureTask = nil
                    try admitVoiceTranscript(result.get(), chatID: chatID, receipts: receipts,
                                             submitTranscript: submitTranscript)
                    guard isCurrent(token) else { return }
                    captureID = UUID()
                    voiceCaptureTask = makeVoiceCaptureTask(
                        id: captureID, token: token, chatID: chatID, provider: sttProvider, events: events
                    )
                    voiceCaptureID = captureID
                case .speech(let chunk):
                    if let activeCaptureID = voiceCaptureID,
                       activeCaptureID == captureID, voiceCaptureTask != nil {
                        voiceCaptureFinishRequested = activeCaptureID
                        capture.finish()
                        let result = await events.waitForCapture(id: activeCaptureID)
                        guard isCurrent(token) else { return }
                        voiceCaptureID = nil
                        voiceCaptureTask = nil
                        try admitVoiceTranscript(result.get(), chatID: chatID, receipts: receipts,
                                                 submitTranscript: submitTranscript)
                    }
                    guard isCurrent(token) else { return }
                    activeMessageID = chunk.messageID
                    try await synthesizeAndPlayBounded(
                        chunk.text, provider: ttsProvider, chatID: chunk.chatID, messageID: chunk.messageID,
                        generation: token, source: chunk.source
                    )
                    guard isCurrent(token) else { return }
                    activeMessageID = nil
                    captureID = UUID()
                    voiceCaptureTask = makeVoiceCaptureTask(
                        id: captureID, token: token, chatID: chatID, provider: sttProvider, events: events
                    )
                    voiceCaptureID = captureID
                case .assistantFailure(let message):
                    failIfCurrent(token, chatID: chatID, message: message)
                    return
                }
            }
        } catch {
            failIfCurrent(token, chatID: chatID, error: error)
        }
    }

    /// Creates one identity-scoped capture/transcription task for the Voice Mode supervisor.
    private func makeVoiceCaptureTask(
        id: UUID,
        token: UUID,
        chatID: UUID,
        provider: AudioProviderConfig,
        events: AudioVoiceEventMailbox
    ) -> Task<String?, any Error> {
        let revision = voiceMuteRevision
        let task = Task<String?, any Error> { [weak self] in
            guard let self else { throw CancellationError() }
            do {
                while isVoiceMuted {
                    try Task.checkCancellation()
                    guard isCurrent(token) else { throw CancellationError() }
                    try await Task.sleep(for: .milliseconds(50))
                }
                try Task.checkCancellation()
                guard isCurrent(token) else { throw CancellationError() }
                status = .requestingMicrophone(chatID, .voiceMode)
                let transcript = try await captureAndTranscribe(
                    generation: token, chatID: chatID, intent: .voiceMode, provider: provider, captureID: id
                )
                return revision == voiceMuteRevision ? transcript : nil
            } catch {
                // Mute cancellation is a discarded utterance, while Stop and real failures stay terminal.
                if isCurrent(token), revision != voiceMuteRevision { return nil }
                throw error
            }
        }
        Task {
            let result = await task.result
            await events.publishCapture(id: id, result: result)
            await events.enqueueControl(.captureCompleted(id, result), priority: true)
        }
        return task
    }

    /// Submits only nonempty recognized speech and preserves the store's FIFO receipt identities.
    private func admitVoiceTranscript(
        _ transcript: String?,
        chatID: UUID,
        receipts: AudioVoiceReceiptMailbox,
        submitTranscript: @MainActor (UUID, String) -> TextSubmissionReceipt
    ) throws {
        guard let transcript, !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let receipt = submitTranscript(chatID, transcript)
        guard (receipt.result == .started || receipt.result == .queued),
              receipt.userMessageID != nil, receipt.assistantMessageID != nil,
              receipts.enqueue(receipt) else {
            throw AudioOperationFailure.voiceTurnRejected
        }
    }

    /// Consumes exact admitted user receipts in FIFO order and streams their completed answer text to speech.
    private func consumeVoiceReceipts(
        token: UUID,
        chatID: UUID,
        ttsProvider: AudioProviderConfig,
        receipts: AudioVoiceReceiptMailbox,
        events: AudioVoiceEventMailbox,
        awaitAssistant: @escaping AudioVoiceAssistantFeed
    ) async {
        do {
            while isCurrent(token), let receipt = await receipts.next() {
                guard isCurrent(token) else { return }
                guard let assistantMessageID = receipt.assistantMessageID else { continue }
                let segmenter = AudioSpeechSegmenter(speed: ttsProvider.speed, sentencesPerChunk: ttsProvider.sentencesPerChunk, emitFirstSentence: true)
                var hasSpeech = false
                let emit: AudioVoiceTextEmitter = { [weak self] source, text in
                    guard let self, isCurrent(token) else { throw CancellationError() }
                    if source == .thought && !voiceModeThoughtVoicingEnabled(chatID: chatID) {
                        segmenter.discardThoughtRemainder()
                        await events.setThoughtVoicing(false, chatID: chatID)
                        return
                    }
                    if source == .thought { await events.setThoughtVoicing(true, chatID: chatID) }
                    hasSpeech = hasSpeech || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    try await segmenter.append(text, source: source) { chunkSource, chunkText in
                        try await events.enqueueSpeech(AudioSpeechChunk(
                            chatID: chatID, messageID: assistantMessageID, source: chunkSource, text: chunkText
                        ))
                    }
                }
                let completed = try await awaitAssistant(chatID, receipt, token, emit)
                guard isCurrent(token) else { return }
                guard completed else {
                    await events.discardSpeech(chatID: chatID, messageID: assistantMessageID)
                    await events.finishRetiringSpeech(messageID: assistantMessageID)
                    continue
                }
                try await segmenter.finish { source, remainder in
                    if source == .thought && !voiceModeThoughtVoicingEnabled(chatID: chatID) { return }
                    try await events.enqueueSpeech(AudioSpeechChunk(
                        chatID: chatID, messageID: assistantMessageID, source: source, text: remainder
                    ))
                }
                if !hasSpeech {
                    throw AudioOperationFailure.emptyAssistantAnswer
                }
            }
        } catch {
            guard isCurrent(token) else { return }
            await events.enqueueControl(.assistantFailure(Self.safeMessage(for: error)))
        }
    }

    /// Holds at most one playing response and one encoded lookahead; each keeps its own memory lease.
    @MainActor
    private final class SpeechLookahead {
        private let controller: AudioController
        private let provider: AudioProviderConfig
        private let chatID: UUID
        private let messageID: UUID
        private let token: UUID
        private var pending: Task<Void, any Error>?

        /// Captures one explicit speech generation and its immutable provider profile.
        init(controller: AudioController, provider: AudioProviderConfig, chatID: UUID, messageID: UUID, token: UUID) {
            self.controller = controller
            self.provider = provider
            self.chatID = chatID
            self.messageID = messageID
            self.token = token
        }

        /// Synthesizes the next chunk during playback, then hands it over in source order with no unbounded queue.
        func enqueue(_ text: String, source: AudioSpeechSource) async throws {
            if source == .thought && !controller.voiceModeThoughtVoicingEnabled(chatID: chatID) { return }
            if pending == nil { controller.status = .synthesizing(chatID, messageID) }
            let prepared: PreparedSpeech
            do { prepared = try await controller.prepareSpeech(text, provider: provider, token: token) }
            catch AudioOperationFailure.audioTooLarge {
                try await drain()
                let pieces = AudioController.splitSpeechText(text)
                guard pieces.count == 2 else { throw AudioOperationFailure.audioTooLarge }
                for piece in pieces {
                    try await controller.synthesizeAndPlayBounded(piece, provider: provider, chatID: chatID,
                        messageID: messageID, generation: token, source: source, splitDepth: 1)
                }
                return
            }
            catch AudioOperationFailure.memoryBudgetExceeded where pending != nil {
                // This failure is admission before transport starts. Let current playback release
                // its ceiling, then fall back to serial synthesis rather than raising the RAM cap.
                try await drain()
                prepared = try await controller.prepareSpeech(text, provider: provider, token: token)
            }
            do {
                try await drain()
                try Task.checkCancellation()
                guard controller.isCurrent(token) else { throw CancellationError() }
                let started = PlaybackAdmission()
                pending = Task { [controller, provider, chatID, messageID, token] in
                    defer { started.signal() }
                    try await controller.playPreparedSpeech(prepared, text: text, source: source,
                        provider: provider, chatID: chatID, messageID: messageID, token: token,
                        onAdmitted: { started.signal() })
                }
                // The playback ceiling must be admitted before looking ahead, otherwise the
                // next encoded lease could crowd out the first decoder at low session limits.
                await started.wait()
            } catch {
                prepared.data.removeAll(keepingCapacity: false)
                await controller.budget.release(prepared.reservation)
                throw error
            }
        }

        /// Waits for the final playing response, propagating native playback failure.
        func drain() async throws {
            guard let pending else { return }
            defer { self.pending = nil }
            try await pending.value
        }

        /// Joins the owned playback task on cancellation so no detached audio or lease outlives this operation.
        func cancelAndDrain() async {
            pending?.cancel()
            _ = try? await pending?.value
            pending = nil
        }
    }

    /// One MainActor handshake proving playback admission before the producer reserves its next encoded response.
    @MainActor
    private final class PlaybackAdmission {
        private var signaled = false
        private var waiter: CheckedContinuation<Void, Never>?
        /// Waits for admission or terminal failure without polling or blocking the main actor.
        func wait() async {
            if signaled { return }
            await withCheckedContinuation { waiter = $0 }
        }
        /// Releases the producer exactly once, including failed playback startup.
        func signal() {
            guard !signaled else { return }
            signaled = true
            waiter?.resume()
            waiter = nil
        }
    }

    /// Encoded lookahead bytes whose lease must be released or transferred exactly once.
    @MainActor
    private final class PreparedSpeech {
        var data: Data
        let reservation: Reservation
        /// Transfers encoded bytes and their lease to one ordered playback task.
        init(data: Data, reservation: Reservation) { self.data = data; self.reservation = reservation }
    }

    /// Admits only bounded encoded bytes while the preceding response may still own its decoded playback ceiling.
    private func prepareSpeech(_ text: String, provider: AudioProviderConfig, token: UUID) async throws -> PreparedSpeech {
        let reservation: Reservation
        do { reservation = try await budget.reserveAudioOperation(bytes: Int64(AudioLimits.synthesisResponseMaxBytes)) }
        catch { throw AudioOperationFailure.memoryBudgetExceeded }
        do {
            try Task.checkCancellation()
            guard isCurrent(token) else { throw CancellationError() }
            let data = try await client.synthesize(text: text, provider: provider)
            guard data.count <= AudioLimits.synthesisResponseMaxBytes else { throw AudioOperationFailure.audioTooLarge }
            try Task.checkCancellation()
            guard isCurrent(token) else { throw CancellationError() }
            return PreparedSpeech(data: data, reservation: reservation)
        } catch {
            await budget.release(reservation)
            if case AudioProviderError.memoryBudgetExceeded = error { throw AudioOperationFailure.memoryBudgetExceeded }
            throw error
        }
    }

    /// Decodes one prepared response after previous playback releases its lease; oversized responses keep adaptive splitting.
    private func playPreparedSpeech(_ prepared: PreparedSpeech, text: String, source: AudioSpeechSource,
        provider: AudioProviderConfig, chatID: UUID, messageID: UUID, token: UUID,
        onAdmitted: () -> Void) async throws {
        var reservation = prepared.reservation
        do {
            if source == .thought && !voiceModeThoughtVoicingEnabled(chatID: chatID) {
                prepared.data.removeAll(keepingCapacity: false)
                await budget.release(reservation)
                return
            }
            do { reservation = try await budget.resizeAudioOperation(reservation, to: Int64(AudioLimits.operationPeakMaxBytes)) }
            catch { throw AudioOperationFailure.memoryBudgetExceeded }
            try Task.checkCancellation()
            guard isCurrent(token) else { throw CancellationError() }
            onAdmitted()
            try await waitForSpeechResume(token)
            status = .speaking(chatID, messageID)
            try await playback.play(data: prepared.data)
            prepared.data.removeAll(keepingCapacity: false)
            await budget.release(reservation)
            if isCurrent(token) { status = .waitingForAssistant(chatID, messageID) }
        } catch {
            prepared.data.removeAll(keepingCapacity: false)
            await budget.release(reservation)
            if case AudioPlaybackFailure.playbackLimit = error {
                let pieces = Self.splitSpeechText(text)
                guard pieces.count == 2 else { throw error }
                for piece in pieces {
                    try await synthesizeAndPlayBounded(piece, provider: provider, chatID: chatID,
                        messageID: messageID, generation: token, source: source, splitDepth: 1)
                }
            } else { throw error }
        }
    }

    /// Synthesizes one bounded segment and recursively reduces it when native playback rejects its duration.
    private func synthesizeAndPlayBounded(
        _ text: String,
        provider: AudioProviderConfig,
        chatID: UUID,
        messageID: UUID?,
        generation token: UUID,
        source: AudioSpeechSource,
        splitDepth: Int = 0
    ) async throws {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        do {
            try await synthesizeAndPlay(
                text, provider: provider, chatID: chatID, messageID: messageID, generation: token
            )
        } catch AudioPlaybackFailure.playbackLimit where splitDepth < 3 {
            let pieces = Self.splitSpeechText(text)
            guard pieces.count == 2 else { throw AudioPlaybackFailure.playbackLimit }
            for piece in pieces {
                try Task.checkCancellation()
                guard isCurrent(token) else { throw CancellationError() }
                try await synthesizeAndPlayBounded(
                    piece, provider: provider, chatID: chatID, messageID: messageID,
                    generation: token, source: source, splitDepth: splitDepth + 1
                )
            }
        } catch AudioOperationFailure.audioTooLarge where splitDepth < 3 {
            let pieces = Self.splitSpeechText(text)
            guard pieces.count == 2 else { throw AudioOperationFailure.audioTooLarge }
            for piece in pieces {
                try Task.checkCancellation()
                guard isCurrent(token) else { throw CancellationError() }
                try await synthesizeAndPlayBounded(
                    piece, provider: provider, chatID: chatID, messageID: messageID,
                    generation: token, source: source, splitDepth: splitDepth + 1
                )
            }
        }
    }

    /// Splits at a nearby whitespace or sentence boundary while retaining every original character.
    private static func splitSpeechText(_ text: String) -> [String] {
        let characters = Array(text)
        guard characters.count > 1 else { return [] }
        let midpoint = characters.count / 2
        let searchRadius = min(midpoint, 96)
        var splitAfter = midpoint
        for distance in 0...searchRadius {
            let left = midpoint - distance
            if left > 0, isSpeechSplitBoundary(characters[left - 1]) { splitAfter = left; break }
            let right = midpoint + distance
            if right < characters.count, isSpeechSplitBoundary(characters[right]) { splitAfter = right + 1; break }
        }
        if splitAfter <= 0 || splitAfter >= characters.count { splitAfter = midpoint }
        return [String(characters[..<splitAfter]), String(characters[splitAfter...])]
    }

    /// Recognizes boundaries suitable for dividing a rejected provider audio response.
    private static func isSpeechSplitBoundary(_ character: Character) -> Bool {
        character.isWhitespace || character.unicodeScalars.contains { ".!?。！？".unicodeScalars.contains($0) }
    }

    /// Covers returned encoded bytes during synthesis, then grows the lease before playback can decode them.
    private func synthesizeAndPlay(
        _ text: String,
        provider: AudioProviderConfig,
        chatID: UUID,
        messageID: UUID?,
        generation token: UUID
    ) async throws {
        status = .synthesizing(chatID, messageID)
        var reservation: Reservation
        do {
            reservation = try await budget.reserveAudioOperation(bytes: Int64(AudioLimits.synthesisResponseMaxBytes))
        } catch {
            throw AudioOperationFailure.memoryBudgetExceeded
        }
        do {
            try Task.checkCancellation()
            guard isCurrent(token) else { throw CancellationError() }
            var data = try await client.synthesize(text: text, provider: provider)
            guard data.count <= AudioLimits.synthesisResponseMaxBytes else {
                throw AudioOperationFailure.audioTooLarge
            }
            try Task.checkCancellation()
            guard isCurrent(token) else { throw CancellationError() }
            // The provider client has released its network scratch reservation. Only now
            // reserve the playback ceiling; the encoded bytes stay covered during this hop.
            do {
                reservation = try await budget.resizeAudioOperation(reservation, to: Int64(AudioLimits.operationPeakMaxBytes))
            } catch { throw AudioOperationFailure.memoryBudgetExceeded }
            try Task.checkCancellation()
            guard isCurrent(token) else { throw CancellationError() }
            try await waitForSpeechResume(token)
            status = .speaking(chatID, messageID)
            try await playback.play(data: data)
            data.removeAll(keepingCapacity: false)
            await budget.release(reservation)
            try Task.checkCancellation()
            guard isCurrent(token) else { throw CancellationError() }
        } catch {
            await budget.release(reservation)
            throw error
        }
    }

    /// Invalidates callbacks before canceling resources so late results cannot change visible state.
    private func invalidateCurrent() {
        generation = nil
        isSpeechPaused = false
        isVoiceMuted = false
        voiceModeGeneration = nil
        activeMessageID = nil
        operationTask?.cancel()
        operationTask = nil
        closeVoicePipelines()
        capture.cancel()
        playback.stop()
    }

    /// Returns whether a callback still belongs to the visible operation generation.
    private func isCurrent(_ token: UUID) -> Bool { generation == token }

    /// Completes the current operation once and returns to idle.
    private func complete(_ token: UUID) {
        guard isCurrent(token) else { return }
        generation = nil
        isSpeechPaused = false
        isVoiceMuted = false
        voiceModeGeneration = nil
        activeMessageID = nil
        operationTask = nil
        closeVoicePipelines()
        status = .idle
    }

    /// Publishes a sanitized failure only while the failing operation still owns the controller.
    private func failIfCurrent(_ token: UUID, chatID: UUID, error: any Error) {
        guard isCurrent(token) else { return }
        generation = nil
        isSpeechPaused = false
        isVoiceMuted = false
        voiceModeGeneration = nil
        activeMessageID = nil
        operationTask = nil
        closeVoicePipelines()
        capture.cancel()
        playback.stop()
        status = .failed(chatID, Self.safeMessage(for: error))
    }

    /// Publishes an already sanitized feed failure and releases every audio-only waiter.
    private func failIfCurrent(_ token: UUID, chatID: UUID, message: String) {
        guard isCurrent(token) else { return }
        generation = nil
        isSpeechPaused = false
        isVoiceMuted = false
        voiceModeGeneration = nil
        activeMessageID = nil
        operationTask = nil
        closeVoicePipelines()
        capture.cancel()
        playback.stop()
        status = .failed(chatID, message)
    }

    /// Closes bounded Voice Mode mailboxes and cancels only audio producer tasks, leaving chat requests admitted.
    private func closeVoicePipelines() {
        voiceReceiptMailbox?.close()
        voiceReceiptMailbox = nil
        if let events = voiceEventMailbox { Task { await events.close() } }
        voiceEventMailbox = nil
        voiceAnswerTask?.cancel()
        voiceAnswerTask = nil
        voiceCaptureTask?.cancel()
        voiceCaptureTask = nil
        voiceCaptureID = nil
        voiceCaptureFinishRequested = nil
    }

    /// Presents a local validation or selection error without starting audio work.
    private func fail(chatID: UUID, message: String) {
        guard mayStartWorkflow() else { return }
        status = .failed(chatID, message)
    }

    /// Shows a sanitized local blocker without replacing another active audio operation.
    func showFailure(chatID: UUID, message: String) {
        fail(chatID: chatID, message: message)
    }

    /// Allows a new action only after the previous audio action has completed or failed.
    private func mayStartWorkflow() -> Bool {
        switch status {
        case .idle, .failed: return true
        default: return false
        }
    }

    /// Maps known failures to stable messages and never displays raw transport or provider error text.
    private static func safeMessage(for error: any Error) -> String {
        if error is CancellationError { return "Audio operation stopped." }
        if let providerError = error as? AudioProviderError { return providerError.localizedDescription }
        if let failure = error as? AudioCaptureFailure {
            switch failure {
            case .permissionDenied: return "Microphone access is unavailable. Allow access in System Settings and try again."
            case .inputUnavailable: return "No microphone input is available."
            case .unsupportedFormat: return "The microphone format is not supported for bounded recording."
            case .alreadyRecording: return "A recording is already active."
            case .audioTooLarge: return "The recording exceeded the 16 MiB audio limit."
            }
        }
        if let failure = error as? AudioPlaybackFailure {
            switch failure {
            case .invalidAudio: return "The audio provider returned an unsupported audio format."
            case .playbackLimit: return "An audio segment exceeds the playback duration or decoded-memory limit."
            case .playbackFailed: return "Audio playback could not start or finish."
            }
        }
        if let failure = error as? AudioOperationFailure {
            switch failure {
            case .memoryBudgetExceeded: return "There is not enough session memory for audio. Wait for other tasks, remove retained content, or raise Session memory limit in Settings."
            case .emptyTranscript: return "No speech was recognized. Nothing was sent."
            case .emptyAssistantAnswer: return "The assistant answer contained no text to speak."
            case .voiceTurnRejected: return "Voice Mode could not admit the utterance. Check provider selection and available session memory."
            case .audioTooLarge: return "The audio provider response exceeded the 16 MiB limit."
            case .assistantRequestFailed: return "The chat response did not complete, so Voice Mode stopped."
            case .speechBacklogExceeded: return "Voice Mode could not keep the bounded speech queue."
        }
        }
        return "The audio operation failed."
    }
}

/// Failures local to audio orchestration; descriptions are deliberately mapped by the controller.
enum AudioOperationFailure: Error {
    case memoryBudgetExceeded
    case emptyTranscript
    case emptyAssistantAnswer
    case voiceTurnRejected
    case audioTooLarge
    case assistantRequestFailed
    case speechBacklogExceeded
}

/// Streams microphone input into a fixed PCM buffer and emits one in-memory WAV per utterance.
@MainActor
final class NativeAudioCaptureService: AudioCaptureManaging {
    /// Holds the request identity, engine, bounded sample buffer and one capture waiter.
    private final class ActiveCapture {
        /// Identity that prevents delayed tap/watchdog callbacks from finishing a later recording.
        let id: UUID
        let engine: AVAudioEngine
        let samples: AudioCaptureBuffer
        let continuation: CheckedContinuation<AudioCapturedAudio, any Error>
        var watchdog: Task<Void, Never>?

        /// Owns one engine, bounded output buffer and exactly one waiting caller.
        init(id: UUID, engine: AVAudioEngine, samples: AudioCaptureBuffer,
             continuation: CheckedContinuation<AudioCapturedAudio, any Error>) {
            self.id = id
            self.engine = engine
            self.samples = samples
            self.continuation = continuation
        }
    }

    private var active: ActiveCapture?
    private var voiceSilenceSeconds: Double = 2

    /// Applies a validated delay to the next capture, leaving any active buffer unchanged.
    func setVoiceSilenceSeconds(_ seconds: Double) {
        voiceSilenceSeconds = seconds.isFinite && (0.5...10).contains(seconds) ? seconds : 2
    }
    private let authorization: any MicrophoneAuthorizationManaging
    private var permissionRequestID: UUID?
    private var permissionContinuation: CheckedContinuation<Void, any Error>?

    /// Exposes only whether a permission wait is active for deterministic lifecycle checks.
    var isWaitingForPermission: Bool { permissionContinuation != nil }

    /// Creates a capture service with a replaceable permission source for lifecycle tests.
    init(authorization: (any MicrophoneAuthorizationManaging)? = nil) {
        self.authorization = authorization ?? SystemMicrophoneAuthorizationManager()
    }

    /// Requests microphone access only after the user starts an audio action, then waits for bounded capture.
    func record(
        intent: AudioCaptureIntent,
        onStarted: @escaping @MainActor () -> Void
    ) async throws -> AudioCapturedAudio {
        let captureID = UUID()
        return try await withTaskCancellationHandler {
            try await recordAfterAuthorization(id: captureID, intent: intent, onStarted: onStarted)
        } onCancel: {
            Task { @MainActor [weak self] in self?.cancel(recordingID: captureID) }
        }
    }

    /// Waits for permission with an operation-scoped continuation, then begins one bounded recording.
    private func recordAfterAuthorization(
        id: UUID,
        intent: AudioCaptureIntent,
        onStarted: @escaping @MainActor () -> Void
    ) async throws -> AudioCapturedAudio {
        guard active == nil, permissionContinuation == nil else { throw AudioCaptureFailure.alreadyRecording }
        try Task.checkCancellation()
        switch authorization.authorizationStatus() {
        case .authorized: break
        case .notDetermined:
            try await requestPermission(id: id)
        default: throw AudioCaptureFailure.permissionDenied
        }
        try Task.checkCancellation()
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<AudioCapturedAudio, any Error>) in
            do { try beginRecording(id: id, intent: intent, continuation: continuation, onStarted: onStarted) }
            catch { continuation.resume(throwing: error) }
        }
    }

    /// Suspends until the permission callback or this recording operation's cancellation resolves it.
    private func requestPermission(id: UUID) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            permissionRequestID = id
            permissionContinuation = continuation
            authorization.requestAccess { [weak self] authorized in
                Task { @MainActor [weak self] in
                    self?.resolvePermission(id: id, authorized: authorized)
                }
            }
        }
    }

    /// Resumes the pending permission waiter once and ignores a late callback from a stopped operation.
    private func resolvePermission(id: UUID, authorized: Bool) {
        guard permissionRequestID == id, let continuation = permissionContinuation else { return }
        permissionRequestID = nil
        permissionContinuation = nil
        if authorized { continuation.resume() }
        else { continuation.resume(throwing: AudioCaptureFailure.permissionDenied) }
    }

    /// Finishes and returns the current bounded WAV buffer.
    func finish() {
        finish(recordingID: nil)
    }

    /// Finishes only the matching capture when called by a delayed watchdog or tap callback.
    private func finish(recordingID: UUID?) {
        guard recordingID.map({ active?.id == $0 }) ?? true,
              let capture = detachActiveCapture() else { return }
        do {
            if capture.samples.hasDetectedSpeech {
                capture.continuation.resume(returning: .speech(try capture.samples.makeWAV()))
            } else {
                capture.samples.discard()
                capture.continuation.resume(returning: .silence)
            }
        }
        catch { capture.continuation.resume(throwing: error) }
    }

    /// Cancels capture without returning its samples.
    func cancel() {
        cancel(recordingID: nil)
    }

    /// Cancels only the capture owned by one task's cancellation handler.
    private func cancel(recordingID: UUID?) {
        let matchesPermission = recordingID.map { permissionRequestID == $0 } ?? true
        if matchesPermission, let continuation = permissionContinuation {
            permissionRequestID = nil
            permissionContinuation = nil
            continuation.resume(throwing: CancellationError())
            return
        }
        guard recordingID.map({ active?.id == $0 }) ?? true,
              let capture = detachActiveCapture() else { return }
        capture.samples.discard()
        capture.continuation.resume(throwing: CancellationError())
    }

    /// Configures one input tap, starts a watchdog and transfers sample work to a fixed bounded buffer.
    private func beginRecording(
        id: UUID,
        intent: AudioCaptureIntent,
        continuation: CheckedContinuation<AudioCapturedAudio, any Error>,
        onStarted: @escaping @MainActor () -> Void
    ) throws {
        guard AVCaptureDevice.default(for: .audio) != nil else {
            throw AudioCaptureFailure.inputUnavailable
        }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let sampleRate = format.sampleRate
        let channels = Int(format.channelCount)
        guard sampleRate.isFinite, sampleRate > 0, channels > 0 else {
            throw AudioCaptureFailure.inputUnavailable
        }
        guard sampleRate.isFinite, (8_000...48_000).contains(sampleRate), (1...2).contains(channels) else {
            throw AudioCaptureFailure.unsupportedFormat
        }
        guard format.commonFormat == .pcmFormatFloat32, !format.isInterleaved else {
            throw AudioCaptureFailure.unsupportedFormat
        }
        let samples = AudioCaptureBuffer(sampleRate: sampleRate, channels: channels, maximumDuration: 120, silenceSeconds: voiceSilenceSeconds)
        let capture = ActiveCapture(id: id, engine: engine, samples: samples, continuation: continuation)
        active = capture
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self, weak samples] buffer, _ in
            guard let samples else { return }
            if samples.append(buffer, endpointSilence: intent == .voiceMode) {
                Task { @MainActor [weak self] in self?.finish(recordingID: id) }
            }
        }
        engine.prepare()
        do { try engine.start() }
        catch {
            _ = detachActiveCapture()
            samples.discard()
            throw AudioCaptureFailure.inputUnavailable
        }
        onStarted()
        capture.watchdog = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000_000)
            guard !Task.isCancelled else { return }
            self?.finish(recordingID: id)
        }
    }

    /// Removes the tap, stops its engine and detaches the one completion before returning ownership.
    private func detachActiveCapture() -> ActiveCapture? {
        guard let capture = active else { return nil }
        active = nil
        capture.watchdog?.cancel()
        capture.engine.inputNode.removeTap(onBus: 0)
        capture.engine.stop()
        return capture
    }
}

/// Holds the bounded mono samples and performs the real-time downmix/silence check.
final class AudioCaptureBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private let sampleRate: Double
    private let channels: Int
    private let maximumFrames: Int
    private var samples: UnsafeMutablePointer<Int16>?
    private var frameCount = 0
    private var speechDetected = false
    private var quietFrameCount = 0
    private let silenceSeconds: Double

    /// Reads the voice-level detector result after the real-time tap has been removed.
    var hasDetectedSpeech: Bool {
        lock.lock()
        defer { lock.unlock() }
        return speechDetected
    }

    /// Allocates a fixed PCM16 mono buffer for at most the requested recording duration.
    init(sampleRate: Double, channels: Int, maximumDuration: Double, silenceSeconds: Double = 2) {
        self.sampleRate = sampleRate
        self.channels = channels
        self.silenceSeconds = silenceSeconds.isFinite && (0.5...10).contains(silenceSeconds) ? silenceSeconds : 2
        maximumFrames = Int((sampleRate * maximumDuration).rounded(.down))
        samples = .allocate(capacity: maximumFrames)
    }

    /// Frees a capture buffer that was abandoned before WAV conversion completed.
    deinit { samples?.deallocate() }

    /// Converts one Float32 microphone callback into mono PCM16 without retaining input buffers.
    func append(_ buffer: AVAudioPCMBuffer, endpointSilence: Bool) -> Bool {
        guard let channelsData = buffer.floatChannelData else { return true }
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return false }
        lock.lock()
        defer { lock.unlock() }
        guard let samples else { return true }
        let available = max(0, maximumFrames - frameCount)
        let accepted = min(frames, available)
        guard accepted > 0 else { return true }
        var energy = 0.0
        for frame in 0..<accepted {
            var mixed = 0.0
            for channel in 0..<channels {
                let value = Double(channelsData[channel][frame])
                mixed += value.isFinite ? value : 0
            }
            mixed /= Double(channels)
            let clipped = min(1, max(-1, mixed))
            let sample = Int16((clipped * 32_767).rounded())
            samples[frameCount + frame] = sample
            energy += clipped * clipped
        }
        frameCount += accepted
        let level = sqrt(energy / Double(accepted))
        if level >= 0.012 {
            speechDetected = true
            quietFrameCount = 0
        } else if endpointSilence && speechDetected {
            let (next, overflow) = quietFrameCount.addingReportingOverflow(accepted)
            quietFrameCount = overflow ? Int.max : next
        }
        let silenceEnded = endpointSilence && speechDetected && Double(quietFrameCount) >= sampleRate * silenceSeconds
        return silenceEnded || frameCount >= maximumFrames || accepted < frames
    }

    /// Encodes the captured samples as a standard 44-byte-header PCM16 mono WAV and releases the sample array.
    func makeWAV() throws -> Data {
        lock.lock()
        guard let samples else {
            lock.unlock()
            throw AudioCaptureFailure.audioTooLarge
        }
        guard frameCount > 0 else {
            samples.deallocate()
            self.samples = nil
            lock.unlock()
            throw AudioCaptureFailure.audioTooLarge
        }
        let payloadBytes = frameCount * MemoryLayout<Int16>.size
        guard payloadBytes <= AudioLimits.transcriptionAudioMaxBytes - 44 else {
            samples.deallocate()
            self.samples = nil
            lock.unlock()
            throw AudioCaptureFailure.audioTooLarge
        }
        let rate = UInt32(sampleRate.rounded())
        var wav = Data()
        wav.reserveCapacity(payloadBytes + 44)
        wav.append(contentsOf: Array("RIFF".utf8))
        Self.append(UInt32(payloadBytes + 36), to: &wav)
        wav.append(contentsOf: Array("WAVEfmt ".utf8))
        Self.append(UInt32(16), to: &wav)
        Self.append(UInt16(1), to: &wav)
        Self.append(UInt16(1), to: &wav)
        Self.append(rate, to: &wav)
        Self.append(rate * 2, to: &wav)
        Self.append(UInt16(2), to: &wav)
        Self.append(UInt16(16), to: &wav)
        wav.append(contentsOf: Array("data".utf8))
        Self.append(UInt32(payloadBytes), to: &wav)
        // Both supported macOS CPU families (arm64 and x86_64) are little-endian,
        // so the contiguous PCM16 copy already matches WAV byte order.
        wav.append(contentsOf: UnsafeRawBufferPointer(start: samples, count: payloadBytes))
        samples.deallocate()
        self.samples = nil
        lock.unlock()
        return wav
    }

    /// Discards retained sample memory when capture is canceled.
    func discard() {
        lock.lock()
        samples?.deallocate()
        samples = nil
        frameCount = 0
        lock.unlock()
    }

    /// Appends a fixed-width integer to WAV data in little-endian byte order.
    private static func append<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
    }
}

/// Plays compressed provider data after checking decoded duration and format limits.
@MainActor
final class NativeAudioPlaybackService: NSObject, AudioPlaybackManaging {
    private var player: AVAudioPlayer?
    private var delegateBridge: AudioPlayerDelegateBridge?
    private var playerID: UUID?
    private var continuation: CheckedContinuation<Void, any Error>?
    private var watchdog: Task<Void, Never>?

    /// Validates player metadata before preparing or starting the decoder.
    func play(data: Data) async throws {
        guard !data.isEmpty, data.count <= AudioLimits.synthesisResponseMaxBytes else {
            throw AudioPlaybackFailure.invalidAudio
        }
        if continuation != nil { stop() }
        try Task.checkCancellation()
        guard Self.hasSupportedAudioSignature(data) else { throw AudioPlaybackFailure.invalidAudio }
        let next: AVAudioPlayer
        do { next = try AVAudioPlayer(data: data) }
        catch { throw AudioPlaybackFailure.invalidAudio }
        let duration = next.duration
        let sampleRate = next.format.sampleRate
        let channels = next.numberOfChannels
        let decodedBytes = duration * sampleRate * Double(channels) * 4
        guard duration.isFinite, duration > 0, duration <= 120,
              sampleRate.isFinite, sampleRate > 0, sampleRate <= 48_000,
              (1...2).contains(channels), decodedBytes.isFinite,
              decodedBytes <= Double(AudioLimits.operationPeakMaxBytes) else {
            throw AudioPlaybackFailure.playbackLimit
        }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, any Error>) in
                playerID = id
                player = next
                continuation = waiter
                let bridge = AudioPlayerDelegateBridge(operationID: id) { [weak self] operationID, event in
                    self?.handlePlayerEvent(event, operationID: operationID)
                }
                delegateBridge = bridge
                next.delegate = bridge
                guard next.prepareToPlay(), next.play() else {
                    finish(.failure(AudioPlaybackFailure.playbackFailed), playerID: id)
                    return
                }
                armWatchdog(playerID: id)

            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.stop(playerID: id) }
        }
    }

    /// Suspends decoder playback and its wall-clock watchdog without ending the operation.
    func pause() {
        player?.pause()
        watchdog?.cancel()
        watchdog = nil
    }

    /// Resumes the same decoder and grants only its remaining audio duration plus completion grace.
    func resume() {
        guard let player, let playerID, !player.isPlaying else { return }
        guard player.play() else { finish(.failure(AudioPlaybackFailure.playbackFailed), playerID: playerID); return }
        armWatchdog(playerID: playerID)
    }

    /// Bounds active playback time, excluding user-controlled pause duration.
    private func armWatchdog(playerID id: UUID) {
        watchdog?.cancel()
        guard let player else { return }
        let timeoutSeconds = min(max(0, player.duration - player.currentTime) + 2, 125)
        watchdog = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.playbackTimedOut(playerID: id)
        }
    }

    /// Stops the current player and completes its waiter with cancellation exactly once.
    func stop() {
        guard let playerID else { return }
        stop(playerID: playerID)
    }

    /// Stops only the player created by the matching asynchronous play call.
    private func stop(playerID expectedID: UUID) {
        guard playerID == expectedID, let player else { return }
        player.stop()
        finish(.failure(CancellationError()), playerID: expectedID)
    }

    /// Detaches the player and resumes its sole waiter once.
    private func finish(_ result: Result<Void, any Error>, playerID expectedID: UUID) {
        guard playerID == expectedID else { return }
        watchdog?.cancel()
        watchdog = nil
        player?.delegate = nil
        delegateBridge = nil
        player = nil
        playerID = nil
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(with: result)
    }

    /// Recognizes the actual bytes before asking AVAudioPlayer to inspect or decode them.
    private static func hasSupportedAudioSignature(_ data: Data) -> Bool {
        let bytes = [UInt8](data.prefix(12))
        guard bytes.count >= 4 else { return false }
        if bytes.count >= 12,
           Array(bytes[0..<4]) == Array("RIFF".utf8),
           Array(bytes[8..<12]) == Array("WAVE".utf8) { return true }
        if Array(bytes[0..<4]) == Array("fLaC".utf8) || Array(bytes[0..<3]) == Array("ID3".utf8) { return true }
        if bytes.count >= 2, bytes[0] == 0xff {
            let second = bytes[1]
            let version = (second >> 3) & 0x03
            let layer = (second >> 1) & 0x03
            let isMPEGFrame = (second & 0xe0) == 0xe0 && version != 1 && layer != 0
            let isADTSFrame = (second & 0xf6) == 0xf0
            if isMPEGFrame || isADTSFrame { return true }
        }
        return bytes.count >= 8 && Array(bytes[4..<8]) == Array("ftyp".utf8)
    }

    /// Resolves only the operation UUID retained by the delegate bridge for that player.
    private func handlePlayerEvent(_ event: AudioPlayerDelegateEvent, operationID expectedID: UUID) {
        guard playerID == expectedID else { return }
        switch event {
        case .finished(let successfully):
            if successfully { finish(.success(()), playerID: expectedID) }
            else { finish(.failure(AudioPlaybackFailure.playbackFailed), playerID: expectedID) }
        case .decodeFailed:
            finish(.failure(AudioPlaybackFailure.playbackFailed), playerID: expectedID)
        }
    }

    /// Fails one player if AVAudioPlayer never reports its completion before the bounded duration expires.
    private func playbackTimedOut(playerID expectedID: UUID) {
        guard playerID == expectedID else { return }
        player?.stop()
        finish(.failure(AudioPlaybackFailure.playbackFailed), playerID: expectedID)
    }

}

/// Identifies the terminal outcome of one compressed audio player operation.
private enum AudioPlayerDelegateEvent: Sendable {
    /// Playback reached its natural end with the player-provided result flag.
    case finished(Bool)
    /// AVAudioPlayer failed while decoding compressed response bytes.
    case decodeFailed
}

/// Keeps one immutable operation UUID beside the AVAudioPlayer weak delegate reference.
@MainActor
private final class AudioPlayerDelegateBridge: NSObject, AVAudioPlayerDelegate {
    private let operationID: UUID
    private let handler: @MainActor (UUID, AudioPlayerDelegateEvent) -> Void

    /// Creates a bridge whose event callback is scoped to the player operation's UUID.
    init(operationID: UUID, handler: @escaping @MainActor (UUID, AudioPlayerDelegateEvent) -> Void) {
        self.operationID = operationID
        self.handler = handler
    }

    /// Delivers an event on the main actor without carrying the AVAudioPlayer object across actors.
    private func forward(_ event: AudioPlayerDelegateEvent) {
        handler(operationID, event)
    }

    /// Hops normal completion to the main actor with the captured operation identity.
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in self?.forward(.finished(flag)) }
    }

    /// Hops a decoder failure using only the captured operation identity, not raw error details.
    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor [weak self] in self?.forward(.decodeFailed) }
    }
}
