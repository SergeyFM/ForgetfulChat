// AudioProviderClient.swift — bounded OpenAI-compatible speech requests over the ephemeral transport.
// The service holds audio only in request/response memory and never creates files or logs payloads.
import Foundation

/// Sanitized local failures from speech synthesis and transcription operations.
public enum AudioProviderError: Error, Equatable, Sendable, LocalizedError {
    /// The selected profile does not satisfy its operation contract.
    case invalidConfiguration
    /// Synthesis input exceeded its UTF-8 byte limit.
    case textTooLarge
    /// Synthesis text was empty.
    case emptyText
    /// Transcription input exceeded its encoded WAV byte limit.
    case audioTooLarge
    /// The returned transcript exceeded its decoded UTF-8 byte limit.
    case transcriptTooLarge
    /// A provider response exceeded its bounded response envelope.
    case responseTooLarge
    /// The provider returned an empty, malformed or unexpected success response.
    case invalidResponse
    /// A provider returned a non-success HTTP status without exposing its body.
    case httpStatus(Int)
    /// The bounded provider deadline expired.
    case timeout
    /// The operation was cancelled by its caller.
    case cancelled
    /// The shared session audio allowance could not admit this operation.
    case memoryBudgetExceeded
    /// The transport failed; raw transport details are intentionally omitted.
    case requestFailed

    /// Describes an audio failure without provider URLs, headers or response text.
    public var errorDescription: String? {
        switch self {
        case .invalidConfiguration: "Audio provider settings are invalid."
        case .textTooLarge: "Speech text exceeds 64 KiB."
        case .emptyText: "Speech text must not be empty."
        case .audioTooLarge: "Transcription audio exceeds 16 MiB."
        case .transcriptTooLarge: "Transcription text exceeds 64 KiB."
        case .responseTooLarge: "The audio provider response exceeded its size limit."
        case .invalidResponse: "The audio provider returned an invalid response."
        case .httpStatus(let status): "The audio provider returned HTTP status \(status)."
        case .timeout: "The audio provider request timed out."
        case .cancelled: "The audio provider request was cancelled."
        case .memoryBudgetExceeded: "There is not enough session memory for audio. Wait for other tasks, remove retained content, or raise Session memory limit in Settings."
        case .requestFailed: "The audio provider request failed."
        }
    }
}

/// Sends bounded OpenAI-compatible TTS and STT requests through the RAM-only transport.
public struct AudioProviderClient: Sendable {
    private let transport: any StreamTransport
    private let budget: MemoryBudget?

    /// Creates an audio client with an injectable transport and optional shared session budget.
    public init(
        transport: any StreamTransport = EphemeralStreamTransport(),
        budget: MemoryBudget? = nil
    ) {
        self.transport = transport
        self.budget = budget
    }

    /// Explicitly lists provider voices through a bounded authenticated GET; no synthesis or automatic probe is performed.
    public func discoverVoices(provider: AudioProviderConfig) async throws -> [String] {
        guard provider.kind == .tts, provider.validationIssues.isEmpty else { throw AudioProviderError.invalidConfiguration }
        let limit = 256 * 1024
        var reservation: Reservation?
        if let budget {
            do { reservation = try await budget.reserveAudioOperation(bytes: Int64(limit * 3)) }
            catch { throw AudioProviderError.memoryBudgetExceeded }
        }
        do {
            try Task.checkCancellation()
            var url = try resolveOperation(base: resolveBase(provider.baseURL), relative: provider.voicesPath)
            if provider.voicesIncludeModel {
                guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                    throw AudioProviderError.invalidConfiguration
                }
                components.queryItems = [URLQueryItem(name: "model", value: provider.modelID)]
                guard let scopedURL = components.url else { throw AudioProviderError.invalidConfiguration }
                url = scopedURL
            }
            let headers = try mergedRequestHeaders(auth: provider.auth, custom: provider.customHeaders,
                contentType: "application/json", accept: "application/json")
            let handle = transport.start(StreamRequest(url: url, method: "GET", headers: headers, body: nil,
                firstByteTimeout: Double(provider.firstByteTimeoutSeconds), idleTimeout: Double(provider.idleTimeoutSeconds),
                totalTimeout: Double(provider.totalTimeoutSeconds), maxBodyBytes: limit, redirectPolicy: .reject))
            defer { handle.cancel() }
            let data = try await withTaskCancellationHandler {
                try await Self.collect(handle, maximumBytes: limit)
            } onCancel: { handle.cancel() }
            try Task.checkCancellation()
            let voices = try Self.parseVoices(data)
            if let reservation { await budget?.release(reservation) }
            return voices
        } catch {
            if let reservation { await budget?.release(reservation) }
            throw Self.sanitized(error)
        }
    }

    /// Accepts common voice-list envelopes while bounding identities and refusing malformed partial lists.
    static func parseVoices(_ data: Data) throws -> [String] {
        guard data.count <= 256 * 1024,
              let raw = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            throw AudioProviderError.invalidResponse
        }
        let list: [Any]?
        if let object = raw as? [String: Any] { list = (object["voices"] ?? object["data"]) as? [Any] }
        else { list = raw as? [Any] }
        guard let list, list.count <= 512 else { throw AudioProviderError.invalidResponse }
        var voices: [String] = []
        for item in list {
            let object = item as? [String: Any]
            guard let name = (item as? String) ?? (object?["id"] as? String) ?? (object?["voice_id"] as? String) ?? (object?["name"] as? String),
                  !name.isEmpty, name.utf8.count <= 128,
                  !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
                throw AudioProviderError.invalidResponse
            }
            if !voices.contains(name) { voices.append(name) }
        }
        return voices
    }

    /// Synthesizes bounded text and returns the provider's audio bytes without decoding or staging them.
    public func synthesize(text: String, provider: AudioProviderConfig) async throws -> Data {
        guard provider.kind == .tts, provider.validationIssues.isEmpty else {
            throw AudioProviderError.invalidConfiguration
        }
        guard text.utf8.count <= AudioLimits.synthesisTextMaxBytes else {
            throw AudioProviderError.textTooLarge
        }
        guard !text.isEmpty else { throw AudioProviderError.emptyText }
        let peakBytes = Int64(2 * AudioLimits.synthesisRequestMaxBytes + 3 * AudioLimits.synthesisResponseMaxBytes)
        let response = try await send(
            provider: provider,
            responseLimit: AudioLimits.synthesisResponseMaxBytes,
            requestLimit: AudioLimits.synthesisRequestMaxBytes,
            peakBytes: peakBytes,
            contentType: "application/json",
            accept: "audio/*",
            makeBody: { try Self.speechBody(text: text, provider: provider) }
        )
        guard !response.isEmpty else { throw AudioProviderError.invalidResponse }
        return response
    }

    /// Transcribes bounded WAV bytes and returns only the provider's JSON `text` field.
    public func transcribe(wav: Data, provider: AudioProviderConfig) async throws -> String {
        guard provider.kind == .stt, provider.validationIssues.isEmpty else {
            throw AudioProviderError.invalidConfiguration
        }
        guard !wav.isEmpty else { throw AudioProviderError.invalidResponse }
        guard wav.count <= AudioLimits.transcriptionAudioMaxBytes else {
            throw AudioProviderError.audioTooLarge
        }
        let boundary = Self.makeMultipartBoundary()
        let requestSize = try Self.transcriptionBodySize(wavCount: wav.count, provider: provider, boundary: boundary)
        let peakBytes = Int64(2 * requestSize + 3 * AudioLimits.transcriptionResponseMaxBytes)
        let raw = try await send(
            provider: provider,
            responseLimit: AudioLimits.transcriptionResponseMaxBytes,
            requestLimit: AudioLimits.transcriptionRequestMaxBytes,
            expectedRequestSize: requestSize,
            peakBytes: peakBytes,
            contentType: "multipart/form-data; boundary=\(boundary)",
            accept: "application/json",
            makeBody: { try Self.transcriptionBody(wav: wav, provider: provider, boundary: boundary) }
        )
        guard let object = try? JsonHelpers.decodeObject(data: raw, maxDepth: 8),
              case .string(let transcript)? = object["text"] else {
            throw AudioProviderError.invalidResponse
        }
        guard transcript.utf8.count <= AudioLimits.transcriptionTextMaxBytes else {
            throw AudioProviderError.transcriptTooLarge
        }
        return transcript
    }

    /// Reserves client-owned buffers, builds the request, consumes bounded events and releases on every path.
    private func send(
        provider: AudioProviderConfig,
        responseLimit: Int,
        requestLimit: Int,
        expectedRequestSize: Int? = nil,
        peakBytes: Int64,
        contentType: String,
        accept: String,
        makeBody: () throws -> Data
    ) async throws -> Data {
        var reservation: Reservation?
        if let budget {
            do { reservation = try await budget.reserveAudioOperation(bytes: peakBytes) }
            catch { throw AudioProviderError.memoryBudgetExceeded }
        }
        var handle: (any StreamHandle)?
        do {
            try Task.checkCancellation()
            let url = try resolveOperation(base: resolveBase(provider.baseURL), relative: provider.path)
            let headers = try mergedRequestHeaders(
                auth: provider.auth,
                custom: provider.customHeaders,
                contentType: contentType,
                accept: accept
            )
            let body = try makeBody()
            guard body.count <= requestLimit,
                  expectedRequestSize.map({ $0 == body.count }) ?? true else {
                throw AudioProviderError.invalidConfiguration
            }
            let request = StreamRequest(
                url: url,
                method: "POST",
                headers: headers,
                body: body,
                firstByteTimeout: Double(provider.firstByteTimeoutSeconds),
                idleTimeout: Double(provider.idleTimeoutSeconds),
                totalTimeout: Double(provider.totalTimeoutSeconds),
                maxBodyBytes: responseLimit,
                redirectPolicy: .reject
            )
            let activeHandle = transport.start(request)
            handle = activeHandle
            let response = try await withTaskCancellationHandler {
                try Task.checkCancellation()
                return try await Self.collect(activeHandle, maximumBytes: responseLimit)
            } onCancel: {
                activeHandle.cancel()
            }
            try Task.checkCancellation()
            if let reservation { await budget?.release(reservation) }
            return response
        } catch {
            handle?.cancel()
            if let reservation { await budget?.release(reservation) }
            throw Self.sanitized(error)
        }
    }

    /// Builds the OpenAI speech JSON body while limiting JSON expansion before it reaches transport.
    private static func speechBody(text: String, provider: AudioProviderConfig) throws -> Data {
        var object: [String: Any] = [
            "model": provider.modelID,
            "input": text,
            "speed": provider.speed,
            "response_format": provider.responseFormat
        ]
        if let voice = provider.voice, !voice.isEmpty { object["voice"] = voice }
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        guard data.count <= AudioLimits.synthesisRequestMaxBytes else {
            throw AudioProviderError.invalidConfiguration
        }
        return data
    }

    /// Calculates multipart byte size before allocating its WAV-bearing body.
    private static func transcriptionBodySize(
        wavCount: Int,
        provider: AudioProviderConfig,
        boundary: String
    ) throws -> Int {
        var size = 0
        for part in transcriptionTextParts(provider: provider, boundary: boundary) {
            let (next, overflow) = size.addingReportingOverflow(part.utf8.count)
            guard !overflow else { throw AudioProviderError.audioTooLarge }
            size = next
        }
        let (withWav, overflow) = size.addingReportingOverflow(wavCount)
        let closing = "\r\n--\(boundary)--\r\n".utf8.count
        let (total, closingOverflow) = withWav.addingReportingOverflow(closing)
        guard !overflow, !closingOverflow, total <= AudioLimits.transcriptionRequestMaxBytes else {
            throw AudioProviderError.audioTooLarge
        }
        return total
    }

    /// Builds the bounded multipart transcription request with one WAV file part.
    private static func transcriptionBody(wav: Data, provider: AudioProviderConfig, boundary: String) throws -> Data {
        let parts = transcriptionTextParts(provider: provider, boundary: boundary)
        let fixedPartsSize = parts.reduce(0) { $0 + $1.utf8.count }
        let (partialSize, overflow) = fixedPartsSize.addingReportingOverflow(wav.count)
        let closing = "\r\n--\(boundary)--\r\n"
        let (estimated, closingOverflow) = partialSize.addingReportingOverflow(closing.utf8.count)
        guard !overflow, !closingOverflow, estimated <= AudioLimits.transcriptionRequestMaxBytes else {
            throw AudioProviderError.audioTooLarge
        }
        var body = Data()
        body.reserveCapacity(estimated)
        for part in parts { body.append(contentsOf: part.utf8) }
        body.append(wav)
        body.append(contentsOf: closing.utf8)
        guard body.count == estimated else {
            throw AudioProviderError.audioTooLarge
        }
        return body
    }

    /// Returns the ordered multipart headers and text fields for model and optional language.
    private static func transcriptionTextParts(provider: AudioProviderConfig, boundary: String) -> [String] {
        var parts = [
            "--\(boundary)\r\nContent-Disposition: form-data; name=\"model\"\r\n\r\n\(provider.modelID)\r\n",
            "--\(boundary)\r\nContent-Disposition: form-data; name=\"response_format\"\r\n\r\njson\r\n"
        ]
        if let language = provider.language, !language.isEmpty {
            parts.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"language\"\r\n\r\n\(language)\r\n")
        }
        parts.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\nContent-Type: audio/wav\r\n\r\n")
        return parts
    }

    /// Collects arbitrary event chunks under a body cap and enforces the transport status contract.
    private static func collect(_ handle: any StreamHandle, maximumBytes: Int) async throws -> Data {
        var status: Int?
        var response = Data()
        var sawEOF = false
        do {
            for try await event in handle.events {
                try Task.checkCancellation()
                switch event {
                case .headers(let code, _):
                    guard status == nil else { throw AudioProviderError.invalidResponse }
                    status = code
                    guard (200...299).contains(code) else { throw AudioProviderError.httpStatus(code) }
                case .bytes(let chunk):
                    guard status != nil, !sawEOF else { throw AudioProviderError.invalidResponse }
                    let (nextCount, overflow) = response.count.addingReportingOverflow(chunk.count)
                    guard !overflow, nextCount <= maximumBytes else { throw AudioProviderError.responseTooLarge }
                    response.append(chunk)
                case .eof:
                    guard status != nil, !sawEOF else { throw AudioProviderError.invalidResponse }
                    sawEOF = true
                }
            }
        } catch {
            throw sanitized(error)
        }
        try Task.checkCancellation()
        guard status != nil, sawEOF else { throw AudioProviderError.invalidResponse }
        return response
    }

    /// Maps transport failures to safe stable errors without retaining provider body or URL text.
    private static func sanitized(_ error: any Error) -> AudioProviderError {
        if let audioError = error as? AudioProviderError { return audioError }
        if error is CancellationError { return .cancelled }
        guard let transportError = error as? TransportError else { return .requestFailed }
        return switch transportError {
        case .firstByteTimeout, .idleTimeout, .totalTimeout: .timeout
        case .http(let status, _): .httpStatus(status)
        case .redirectRejected: .requestFailed
        case .bodyTooLarge: .responseTooLarge
        case .cancelled: .cancelled
        case .connection: .requestFailed
        }
    }

    /// Creates a fresh boundary token that cannot be confused with user-provided field contents.
    private static func makeMultipartBoundary() -> String { "ForgetfulChat-\(UUID().uuidString)" }
}
