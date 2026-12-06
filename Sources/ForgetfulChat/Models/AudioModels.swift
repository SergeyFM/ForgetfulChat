// AudioModels.swift — bounded, RAM-only audio provider profiles and their limits.
// Profiles contain connection settings only; recorded and generated audio stay in operation memory.
import Foundation

/// Selects the OpenAI-compatible audio operation a profile can perform.
public enum AudioProviderKind: String, Codable, CaseIterable, Hashable, Sendable {
    /// Text-to-speech profile that creates audio bytes from bounded text.
    case tts
    /// Speech-to-text profile that returns bounded transcript text.
    case stt
}

/// Shared byte, time and field limits for OpenAI-compatible audio operations.
public enum AudioLimits {
    /// Maximum UTF-8 request text sent to speech synthesis.
    public static let synthesisTextMaxBytes = 64 * 1024
    /// Maximum encoded audio bytes returned from speech synthesis.
    public static let synthesisResponseMaxBytes = 16 * 1024 * 1024
    /// Maximum JSON request bytes after text escaping and provider fields are encoded.
    public static let synthesisRequestMaxBytes = 400 * 1024
    /// Maximum encoded WAV data accepted for transcription.
    public static let transcriptionAudioMaxBytes = 16 * 1024 * 1024
    /// Maximum decoded transcript UTF-8 bytes accepted from a transcription response.
    public static let transcriptionTextMaxBytes = 64 * 1024
    /// Bounded JSON envelope allowance for a 64 KiB transcript with JSON escaping.
    public static let transcriptionResponseMaxBytes = 400 * 1024
    /// Maximum multipart request size after its WAV bytes and fixed headers are assembled.
    public static let transcriptionRequestMaxBytes = transcriptionAudioMaxBytes + 16 * 1024
    /// Maximum client-owned transient buffers charged to the session audio-operation account.
    public static let operationPeakMaxBytes = 96 * 1024 * 1024
    /// Accepted standard OpenAI speech output formats.
    public static let speechResponseFormats = ["mp3", "wav", "aac", "flac"]
    /// Provider speed bounds accepted by the OpenAI-compatible speech endpoint.
    public static let speedRange = 0.25...4.0
    /// Existing shared provider connection deadline bounds.
    public static let firstByteTimeoutRange = 5...120
    /// Existing shared provider idle deadline bounds.
    public static let idleTimeoutRange = 5...300
    /// Existing shared provider total deadline bounds.
    public static let totalTimeoutRange = 30...1800
}

/// One editable OpenAI-compatible speech profile, constrained to either synthesis or transcription.
public struct AudioProviderConfig: Codable, Hashable, Identifiable, Sendable {
    /// Stable profile identity; copies receive a fresh value.
    public var id: UUID
    /// User-visible profile name.
    public var name: String
    /// Operation supported by this profile.
    public var kind: AudioProviderKind
    /// Absolute HTTP(S) endpoint root, without credentials, query or fragment.
    public var baseURL: String
    /// Relative operation path appended to the endpoint root.
    public var path: String
    /// Authentication policy shared with chat and image providers.
    public var auth: AuthConfig
    /// Ordered custom request headers shared with other providers.
    public var customHeaders: [CustomHeader]
    /// Model identifier sent in the JSON or multipart request.
    public var modelID: String
    /// Optional provider voice name used by speech synthesis.
    public var voice: String?
    /// Explicit voice-list GET path; discovery is never automatic.
    public var voicesPath: String = "audio/voices"
    /// Adds the selected model as a query parameter for model-specific voice APIs such as oMLX.
    public var voicesIncludeModel: Bool = false
    /// Last explicitly discovered voice identifiers, without changing the selected voice.
    public var availableVoices: [String] = []
    /// Sentences combined per TTS request; larger groups reduce network pauses (1–8).
    public var sentencesPerChunk: Int = 2
    /// Quiet seconds after detected speech before Voice Mode submits an utterance (0.5–10).
    public var voiceSilenceSeconds: Double = 2
    /// Speech rate multiplier, in the OpenAI-compatible 0.25–4 range.
    public var speed: Double
    /// Optional language hint sent with transcription requests.
    public var language: String?
    /// Configured TTS response encoding; STT profiles send JSON to receive transcript text.
    public var responseFormat: String
    /// Seconds allowed before response headers or the first response body byte.
    public var firstByteTimeoutSeconds: Int
    /// Seconds allowed between response body bytes.
    public var idleTimeoutSeconds: Int
    /// Fixed total request deadline in seconds.
    public var totalTimeoutSeconds: Int

    /// Creates a draft with the operation's conventional relative path and bounded defaults.
    public init(id: UUID = UUID(), kind: AudioProviderKind = .tts) {
        self.id = id
        self.kind = kind
        self.name = kind == .tts ? "TTS provider" : "STT provider"
        self.baseURL = ""
        self.path = kind == .tts ? "audio/speech" : "audio/transcriptions"
        self.auth = .none
        self.customHeaders = []
        self.modelID = ""
        self.voice = nil
        self.speed = 1
        self.language = nil
        self.responseFormat = kind == .tts ? "mp3" : "json"
        self.firstByteTimeoutSeconds = Limits.defaultFirstByteTimeout
        self.idleTimeoutSeconds = Limits.defaultIdleTimeout
        self.totalTimeoutSeconds = Limits.defaultImageTotalTimeout
    }

    /// Returns safe semantic validation messages for Settings and request admission.
    public var validationIssues: [String] { ConfigValidator.validateAudioProvider(self) }

    /// Persisted profile keys; missing newer values are restored to operation defaults.
    private enum CodingKeys: String, CodingKey {
        case id, name, kind, baseURL, path, auth, customHeaders, modelID, voice, speed, language
        case responseFormat, firstByteTimeoutSeconds, idleTimeoutSeconds, totalTimeoutSeconds, voicesPath, voicesIncludeModel, availableVoices, sentencesPerChunk, voiceSilenceSeconds
    }

    /// Decodes an audio profile with backward-compatible defaults for optional tuning fields.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        kind = try values.decode(AudioProviderKind.self, forKey: .kind)
        name = try values.decode(String.self, forKey: .name)
        baseURL = try values.decode(String.self, forKey: .baseURL)
        path = try values.decode(String.self, forKey: .path)
        auth = try values.decode(AuthConfig.self, forKey: .auth)
        customHeaders = try values.decodeIfPresent([CustomHeader].self, forKey: .customHeaders) ?? []
        modelID = try values.decode(String.self, forKey: .modelID)
        voice = try values.decodeIfPresent(String.self, forKey: .voice)
        voicesPath = try values.decodeIfPresent(String.self, forKey: .voicesPath) ?? "audio/voices"
        voicesIncludeModel = try values.decodeIfPresent(Bool.self, forKey: .voicesIncludeModel) ?? false
        availableVoices = try values.decodeIfPresent([String].self, forKey: .availableVoices) ?? []
        sentencesPerChunk = try values.decodeIfPresent(Int.self, forKey: .sentencesPerChunk) ?? 2
        voiceSilenceSeconds = try values.decodeIfPresent(Double.self, forKey: .voiceSilenceSeconds) ?? 2
        speed = try values.decodeIfPresent(Double.self, forKey: .speed) ?? 1
        language = try values.decodeIfPresent(String.self, forKey: .language)
        responseFormat = try values.decodeIfPresent(String.self, forKey: .responseFormat)
            ?? (kind == .tts ? "mp3" : "json")
        firstByteTimeoutSeconds = try values.decodeIfPresent(Int.self, forKey: .firstByteTimeoutSeconds)
            ?? Limits.defaultFirstByteTimeout
        idleTimeoutSeconds = try values.decodeIfPresent(Int.self, forKey: .idleTimeoutSeconds)
            ?? Limits.defaultIdleTimeout
        totalTimeoutSeconds = try values.decodeIfPresent(Int.self, forKey: .totalTimeoutSeconds)
            ?? Limits.defaultImageTotalTimeout
    }
}
