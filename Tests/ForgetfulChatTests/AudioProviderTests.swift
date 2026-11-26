// AudioProviderTests.swift — bounded settings, request, cancellation and error contracts for audio providers.
import Foundation
import Testing
@testable import ForgetfulChat

/// Exercises audio settings compatibility and OpenAI-compatible request behavior with synthetic transports.
@MainActor
struct AudioProviderTests {
    /// Creates a valid synthetic profile with no live endpoint or credential.
    private func provider(_ kind: AudioProviderKind) -> AudioProviderConfig {
        var value = AudioProviderConfig(kind: kind)
        value.name = kind == .tts ? "Synthetic TTS" : "Synthetic STT"
        value.baseURL = "https://audio.synthetic.invalid/v1"
        value.modelID = kind == .tts ? "synthetic-speech" : "synthetic-transcription"
        if kind == .tts { value.voice = "F1" }
        return value
    }

    /// Finds a header without assuming HTTP header-name casing.
    private func header(_ name: String, in headers: [String: String]) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    /// Confirms legacy settings default audio profiles and defaults to empty, then round-trip new profiles.
    @Test func testLegacySettingsDefaultAudioProfilesAndRoundTrip() throws {
        let encodedLegacyBase = try JSONEncoder().encode(AppSettings.initial)
        var legacyObject = try #require(JSONSerialization.jsonObject(with: encodedLegacyBase) as? [String: Any])
        legacyObject.removeValue(forKey: "audioProviders")
        legacyObject.removeValue(forKey: "defaultTTSProviderID")
        legacyObject.removeValue(forKey: "defaultSTTProviderID")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject, options: [.sortedKeys])
        let legacy = try JSONDecoder().decode(AppSettings.self, from: legacyData)
        #expect(legacy.audioProviders.isEmpty)
        #expect(legacy.defaultTTSProviderID == nil)
        #expect(legacy.defaultSTTProviderID == nil)

        var current = legacy
        let tts = provider(.tts)
        let stt = provider(.stt)
        current.audioProviders = [tts, stt]
        current.defaultTTSProviderID = tts.id
        current.defaultSTTProviderID = stt.id
        let roundTrip = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(current))
        #expect(roundTrip == current)
        #expect(roundTrip.resolvedTTSProvider?.id == tts.id)
        #expect(roundTrip.resolvedSTTProvider?.id == stt.id)
    }

    /// Verifies audio profile validation covers endpoint/auth, model, speed, format, deadlines and typed defaults.
    @Test func testAudioSettingsSemanticValidation() {
        let tts = provider(.tts)
        #expect(tts.validationIssues.isEmpty)

        var invalid = tts
        invalid.speed = .infinity
        invalid.responseFormat = "pcm"
        invalid.firstByteTimeoutSeconds = 1
        invalid.auth = AuthConfig(mode: .bearer, secret: "  ")
        #expect(!invalid.validationIssues.isEmpty)

        var settings = AppSettings.initial
        settings.audioProviders = [tts]
        settings.defaultSTTProviderID = tts.id
        #expect(ConfigValidator.validateSettings(settings).contains("Default STT provider is not configured as a transcription provider."))
    }

    /// Exercises audio draft add, update, copy, default and delete behavior without committing settings.
    @Test func testAudioSettingsDraftCRUDAndDefaults() {
        let store = SettingsStore(repository: AudioTestRepository())
        store.loadFromRepository()
        store.beginDraft()
        let original = provider(.tts)
        store.addAudioProvider(original)
        var occupiedCopyName = original
        occupiedCopyName.id = UUID()
        occupiedCopyName.name = "\(original.name)_copy1"
        store.addAudioProvider(occupiedCopyName)
        store.setDefaultTTSProvider(id: original.id)
        var updated = original
        updated.voice = "F2"
        store.updateAudioProvider(updated)
        let copied = store.copyAudioProvider(id: original.id)
        let copiedAgain = store.copyAudioProvider(id: original.id)
        #expect(copied?.id != original.id)
        #expect(copiedAgain?.id != copied?.id)
        #expect(copied?.name == "Synthetic TTS_copy2")
        #expect(copiedAgain?.name == "Synthetic TTS_copy3")
        #expect(copied?.voice == "F2")
        #expect(copied.map { $0.name.count <= 80 } == true)
        var longNameProvider = original
        longNameProvider.id = UUID()
        longNameProvider.name = String(repeating: "L", count: 80)
        store.addAudioProvider(longNameProvider)
        let longNameCopy = store.copyAudioProvider(id: longNameProvider.id)
        #expect(longNameCopy?.name.count == 80)
        #expect(store.draftSettings.defaultTTSProviderID == original.id)
        #expect(store.audioProvidersDraft.count == 6)
        store.removeAudioProvider(id: original.id)
        #expect(store.draftSettings.defaultTTSProviderID == nil)
        #expect(store.audioProvidersDraft.count == 5)
        #expect(!store.audioProvidersDraft.contains(where: { $0.id == original.id }))

        let stt = provider(.stt)
        store.addAudioProvider(stt)
        store.setDefaultSTTProvider(id: stt.id)
        #expect(store.draftSettings.defaultSTTProviderID == stt.id)
        #expect(store.audioProviderDraft(id: stt.id) == stt)
        var otherKindName = provider(.tts)
        otherKindName.id = UUID()
        otherKindName.name = "Synthetic STT_copy1"
        store.addAudioProvider(otherKindName)
        let sttCopy = store.copyAudioProvider(id: stt.id)
        #expect(sttCopy?.name == "Synthetic STT_copy1")
        #expect(store.draftSettings.defaultSTTProviderID == stt.id)
    }

    /// Confirms synthesis serializes the selected profile and auth while returning opaque audio bytes.
    @Test func testSynthesisPayloadAuthenticationAndBinaryResponse() async throws {
        let responseBytes = Data([0x49, 0x44, 0x33, 0x00, 0xFF])
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(
            chunks: [CoordinatorScriptedChunk(data: responseBytes)]
        ))
        var tts = provider(.tts)
        tts.auth = AuthConfig(mode: .bearer, secret: "synthetic-token")
        tts.customHeaders = [CustomHeader(name: "X-Client-Tag", value: "synthetic")]
        tts.responseFormat = "wav"
        let audio = try await AudioProviderClient(transport: transport).synthesize(text: "hello", provider: tts)
        #expect(audio == responseBytes)

        let request = try #require(transport.requests.first)
        #expect(request.url.absoluteString == "https://audio.synthetic.invalid/v1/audio/speech")
        #expect(request.method == "POST")
        #expect(request.redirectPolicy == .reject)
        #expect(request.maxBodyBytes == AudioLimits.synthesisResponseMaxBytes)
        #expect(header("Authorization", in: request.headers) == "Bearer synthetic-token")
        #expect(header("X-Client-Tag", in: request.headers) == "synthetic")
        #expect(header("Content-Type", in: request.headers) == "application/json")
        #expect(header("Accept", in: request.headers) == "audio/*")
        let body = try #require(request.body)
        let object = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(object["model"] as? String == tts.modelID)
        #expect(object["input"] as? String == "hello")
        #expect(object["voice"] as? String == "F1")
        #expect(object["speed"] as? Double == 1)
        #expect(object["response_format"] as? String == "wav")
    }

    /// Verifies multipart field ordering, configured boundary, optional language and exact WAV bytes.
    @Test func testTranscriptionMultipartAndResponseText() async throws {
        let transcript = "recognized words"
        let response = Data(try JSONSerialization.data(withJSONObject: ["text": transcript]))
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(
            chunks: ScriptedTransport.chunks(response, splitAt: [3, 11, 19])
        ))
        var stt = provider(.stt)
        stt.auth = AuthConfig(mode: .header, headerName: "X-API-Key", secret: "synthetic-key")
        stt.language = "en"
        let wav = Data([0x52, 0x49, 0x46, 0x46, 0x00, 0x57, 0x41, 0x56, 0x45, 0xFF])
        #expect(try await AudioProviderClient(transport: transport).transcribe(wav: wav, provider: stt) == transcript)

        let request = try #require(transport.requests.first)
        #expect(request.url.absoluteString == "https://audio.synthetic.invalid/v1/audio/transcriptions")
        #expect(request.redirectPolicy == .reject)
        #expect(header("X-API-Key", in: request.headers) == "synthetic-key")
        #expect(header("Accept", in: request.headers) == "application/json")
        let contentType = try #require(header("Content-Type", in: request.headers))
        let boundaryPrefix = "multipart/form-data; boundary="
        #expect(contentType.hasPrefix(boundaryPrefix))
        let boundary = String(contentType.dropFirst(boundaryPrefix.count))
        let body = try #require(request.body)
        let bodyText = String(decoding: body, as: UTF8.self)
        #expect(bodyText.contains("name=\"model\"\r\n\r\n\(stt.modelID)\r\n"))
        #expect(bodyText.contains("name=\"response_format\"\r\n\r\njson\r\n"))
        #expect(bodyText.contains("name=\"language\"\r\n\r\nen\r\n"))
        let fileHeader = "--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\nContent-Type: audio/wav\r\n\r\n"
        let fileHeaderRange = try #require(body.range(of: Data(fileHeader.utf8)))
        let wavRange = try #require(body.range(of: wav))
        let closingRange = try #require(body.range(of: Data("\r\n--\(boundary)--\r\n".utf8)))
        #expect(bodyText.hasSuffix("\r\n--\(boundary)--\r\n"))
        #expect(bodyText.components(separatedBy: "--\(boundary)").count == 6)
        #expect(fileHeaderRange.lowerBound < wavRange.lowerBound)
        #expect(wavRange.lowerBound < closingRange.lowerBound)
    }

    /// Checks all audio byte and decoded transcript caps before admitting or returning over-limit data.
    @Test func testAudioAndTranscriptCaps() async throws {
        let tts = provider(.tts)
        let oversizedText = String(repeating: "a", count: AudioLimits.synthesisTextMaxBytes + 1)
        let textCapTransport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: []))
        do {
            _ = try await AudioProviderClient(transport: textCapTransport).synthesize(text: oversizedText, provider: tts)
            Issue.record("Oversized synthesis text was admitted")
        } catch let error as AudioProviderError {
            #expect(error == .textTooLarge)
        }
        #expect(textCapTransport.requests.isEmpty)

        var stt = provider(.stt)
        let largeWAV = Data(repeating: 0, count: AudioLimits.transcriptionAudioMaxBytes + 1)
        let wavCapTransport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: []))
        do {
            _ = try await AudioProviderClient(transport: wavCapTransport).transcribe(wav: largeWAV, provider: stt)
            Issue.record("Oversized WAV input was admitted")
        } catch let error as AudioProviderError {
            #expect(error == .audioTooLarge)
        }
        #expect(wavCapTransport.requests.isEmpty)

        let oversizedTranscript = String(repeating: "x", count: AudioLimits.transcriptionTextMaxBytes + 1)
        let json = Data(try JSONSerialization.data(withJSONObject: ["text": oversizedTranscript]))
        let responseTransport = ScriptedTransport(response: CoordinatorScriptedResponse(
            chunks: [CoordinatorScriptedChunk(data: json)]
        ))
        stt.language = nil
        do {
            _ = try await AudioProviderClient(transport: responseTransport).transcribe(wav: Data([1]), provider: stt)
            Issue.record("Oversized transcript was returned")
        } catch let error as AudioProviderError {
            #expect(error == .transcriptTooLarge)
        }

        let oversizedAudio = Data(repeating: 0, count: AudioLimits.synthesisResponseMaxBytes + 1)
        let responseCapTransport = ScriptedTransport(response: CoordinatorScriptedResponse(
            chunks: [CoordinatorScriptedChunk(data: oversizedAudio)]
        ))
        do {
            _ = try await AudioProviderClient(transport: responseCapTransport).synthesize(text: "hello", provider: tts)
            Issue.record("Oversized TTS response was returned")
        } catch let error as AudioProviderError {
            #expect(error == .responseTooLarge)
        }
    }

    /// Verifies audio buffer reservations release after success, HTTP failure and cancellation.
    @Test func testAudioClientBudgetReservationsReleaseOnAllTerminals() async throws {
        let budget = MemoryBudget()
        let successTransport = ScriptedTransport(response: CoordinatorScriptedResponse(
            chunks: [CoordinatorScriptedChunk(data: Data([1, 2, 3]))]
        ))
        let client = AudioProviderClient(transport: successTransport, budget: budget)
        #expect(try await client.synthesize(text: "hello", provider: provider(.tts)) == Data([1, 2, 3]))
        #expect(await budget.reservedBytes == 0)

        let errorTransport = ScriptedTransport(response: CoordinatorScriptedResponse(status: 503, chunks: []))
        do {
            _ = try await AudioProviderClient(transport: errorTransport, budget: budget)
                .synthesize(text: "hello", provider: provider(.tts))
            Issue.record("HTTP error unexpectedly completed audio synthesis")
        } catch let error as AudioProviderError {
            #expect(error == .httpStatus(503))
        }
        #expect(await budget.reservedBytes == 0)

        let waitingTransport = WaitingAudioTransport()
        let waitingClient = AudioProviderClient(transport: waitingTransport, budget: budget)
        let task = Task { try await waitingClient.synthesize(text: "cancel me", provider: provider(.tts)) }
        for _ in 0..<1000 where waitingTransport.handle == nil { await Task.yield() }
        let handle = try #require(waitingTransport.handle)
        #expect(await budget.reservedBytes > 0)
        task.cancel()
        do {
            _ = try await task.value
            Issue.record("Cancelled budgeted synthesis unexpectedly completed")
        } catch let error as AudioProviderError {
            #expect(error == .cancelled)
        }
        #expect(handle.wasCancelled)
        #expect(await budget.reservedBytes == 0)
    }

    /// Confirms the session allowance blocks oversized peak reservations before transport starts.
    @Test func testAudioClientBudgetAdmissionUsesOwnedBufferPeak() async throws {
        let budget = MemoryBudget()
        budget.setLimit(bytes: 64 * 1024 * 1024)
        let occupied = try await budget.reserveAudioOperation(bytes: 20 * 1024 * 1024)
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: []))
        do {
            _ = try await AudioProviderClient(transport: transport, budget: budget)
                .synthesize(text: "hello", provider: provider(.tts))
            Issue.record("Audio request exceeded the remaining session allowance")
        } catch let error as AudioProviderError {
            #expect(error == .memoryBudgetExceeded)
        }
        #expect(transport.requests.isEmpty)
        #expect(await budget.reservedBytes == 20 * 1024 * 1024)
        await budget.release(occupied)
        #expect(await budget.reservedBytes == 0)
    }

    /// Confirms transport cancellation cancels the live handle and surfaces only the stable cancellation error.
    @Test func testCancellationCancelsActiveHandle() async throws {
        let transport = WaitingAudioTransport()
        let client = AudioProviderClient(transport: transport)
        let task = Task { try await client.synthesize(text: "cancel me", provider: provider(.tts)) }
        for _ in 0..<1000 where transport.handle == nil { await Task.yield() }
        let handle = try #require(transport.handle)
        task.cancel()
        do {
            _ = try await task.value
            Issue.record("Cancelled synthesis unexpectedly completed")
        } catch let error as AudioProviderError {
            #expect(error == .cancelled)
        }
        #expect(handle.wasCancelled)
    }

    /// Ensures an HTTP error's synthetic provider URL/body never appears in the public error.
    @Test func testProviderErrorsAreSanitized() async throws {
        let sensitiveMarker = "synthetic-secret-marker"
        let providerMessage = "https://private.synthetic.invalid/path?token=\(sensitiveMarker)"
        let body = Data(try JSONSerialization.data(withJSONObject: ["error": ["message": providerMessage]]))
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(
            status: 401,
            chunks: [CoordinatorScriptedChunk(data: body)]
        ))
        do {
            _ = try await AudioProviderClient(transport: transport).synthesize(text: "hello", provider: provider(.tts))
            Issue.record("Unauthorized provider response unexpectedly succeeded")
        } catch let error as AudioProviderError {
            #expect(error == .httpStatus(401))
            #expect(!(error.errorDescription ?? "").contains(sensitiveMarker))
            #expect(!(error.errorDescription ?? "").contains("private.synthetic.invalid"))
        }
    }
}

/// Read-only test repository used by audio SettingsStore draft tests.
private struct AudioTestRepository: ConfigRepository {
    /// Reports an absent synthetic settings file without creating files.
    func load() -> ConfigLoadState { .absent }
    /// Accepts a save without writing test data.
    func save(_ settings: AppSettings) async throws {}
    /// Restores the absent test state without filesystem side effects.
    func resetToDefaults() async throws {}
    /// Has no temporary files to clean.
    func cleanStaleTempFiles() {}
}

/// A transport that never finishes until the operation owner explicitly cancels its handle.
private final class WaitingAudioTransport: StreamTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var storedHandle: WaitingAudioHandle?

    /// Returns the most recent active synthetic handle.
    var handle: WaitingAudioHandle? { lock.withLock { storedHandle } }

    /// Installs an idle stream and retains the handle for cancellation assertions.
    func start(_ request: StreamRequest) -> any StreamHandle {
        let handle = WaitingAudioHandle()
        lock.withLock { storedHandle = handle }
        return handle
    }
}

/// Exposes an idle event stream and idempotently terminates it when cancelled.
private final class WaitingAudioHandle: StreamHandle, @unchecked Sendable {
    let events: AsyncThrowingStream<StreamEvent, any Error>
    private let lock = NSLock()
    private let continuation: AsyncThrowingStream<StreamEvent, any Error>.Continuation
    private var cancelled = false

    /// Creates a stream that waits for its owner's cancellation signal.
    init() {
        let (events, continuation) = AsyncThrowingStream<StreamEvent, any Error>.makeStream()
        self.events = events
        self.continuation = continuation
    }

    /// Reports whether cancellation reached the underlying stream handle.
    var wasCancelled: Bool { lock.withLock { cancelled } }

    /// Marks the handle cancelled once and wakes its event consumer.
    func cancel() {
        let shouldFinish = lock.withLock { () -> Bool in
            guard !cancelled else { return false }
            cancelled = true
            return true
        }
        if shouldFinish { continuation.finish(throwing: TransportError.cancelled) }
    }
}

