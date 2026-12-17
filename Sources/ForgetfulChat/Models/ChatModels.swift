// ChatModels.swift — in-memory conversation state (R-11/R-12: RAM only).
import Foundation

// MARK: - Roles and parts

/// Wire role for a retained user or assistant turn.
public enum Role: String, Codable, Sendable {
    case user
    case assistant
}

/// Visible lifecycle state; only completed answers enter subsequent context.
public enum MessageState: Sendable {
    /// A user submission waiting for execution; no provider request has started.
    case queued
    /// The request is still streaming and may append thought or answer content.
    case sending
    /// The request completed normally.
    case completed
    /// The user stopped the request; partial content remains accessible.
    case stopped
    /// The request failed; a sanitized error part accompanies the retained content.
    case failed
}

/// Transformed RAM-only attachment content or a bounded explanatory note.
enum AttachmentKind: Sendable {
    /// Image re-encoded to 8-bit PNG or JPEG in RAM (ATT-01/02).
    case image(fileName: String, bytes: Data, mime: String)
    /// UTF-8 text, possibly truncated at the boundary with a note (ATT-03).
    case text(fileName: String, text: String, truncated: Bool)
    /// Small binary sent as an exact base64 block (ATT-04).
    case binary(fileName: String, base64: String)
    /// Oversized binary: name + exact size note only, no full read (ATT-05).
    case note(fileName: String, sizeBytes: Int64)
}

/// Orientation-correct pixel dimensions before or after a resize.
struct PhotoDimensions: Equatable, Sendable {
    let width: Int
    let height: Int
    var label: String { "\(width)x\(height)" }
}

/// One attachment identity and its accounted memory payload.
public struct Attachment: Identifiable, Sendable {
    /// Stable identity used to remove this item from its draft.
    public let id: UUID
    let kind: AttachmentKind
    /// Bytes this attachment contributes to the total budget.
    var reservedBytes: Int64

    /// Original file dimensions and the actual image dimensions at admission.
    var originalPixels: PhotoDimensions? = nil
    var deliveredPixels: PhotoDimensions? = nil

    /// A preview references the sanitized RAM copy, never the source file.
    public var photoData: Data? {
        guard case .image(_, let bytes, _) = kind else { return nil }
        return bytes
    }

    /// Show a resize only when it changed the pixel dimensions.
    public var photoCaption: String {
        guard let originalPixels, let deliveredPixels, originalPixels != deliveredPixels else { return fileName }
        return "\(fileName) (\(originalPixels.label) -> \(deliveredPixels.label))"
    }

    /// Whether this validated attachment is usable as a local visual target.
    public var isReferenceImage: Bool {
        if case .image = kind { return true }
        return false
    }

    /// Sanitized basename presented to the user without its source path.
    public var fileName: String {
        switch kind {
        case .image(let n, _, _), .text(let n, _, _), .binary(let n, _), .note(let n, _): return n
        }
    }
}

/// A failed/unsuitable dropped item with its stable rejection reason (ATT-06).
public struct AttachmentRejection: Identifiable, Sendable {
    /// Stable identity used to dismiss this draft rejection.
    public let id = UUID()
    /// Sanitized basename presented to the user without its source path.
    public let fileName: String
    /// Safe, actionable explanation for why this file was not attached.
    public let reason: String
}

// MARK: - Messages

/// Encoding of a source-backed file-card payload.
public enum FileCardEncoding: Sendable, Equatable {
    /// The saved bytes are the exact answer-text bytes in the captured source range.
    case raw
    /// The source range contains base64 text with optional ASCII whitespace.
    case base64
}

/// Save action required to materialize or fetch a companion file.
public enum FileCardKind: Sendable {
    /// A validated source range that is materialized only after an explicit Save action.
    case inlineSource(payloadRange: Range<Int>, encoding: FileCardEncoding, mimeType: String?)
    /// Allowlisted HTTP(S) URL retained without contacting its host.
    case remote(URL)
    /// A matched file-like block that failed safe decoding or validation.
    case invalid(String)
}

/// Stable identity and bounded metadata of an answer-derived saveable item.
public struct FileCard: Identifiable, Sendable {
    /// UTF-8 source range plus card kind; repeated incremental parsing does not duplicate this card.
    public let id: String
    /// Validated inline bytes, explicit-fetch URL, or a local decode failure.
    public let kind: FileCardKind
    /// Sanitized output basename, capped by the parser's production limit.
    public let fileName: String
    /// Known inline byte count; remote assets do not trigger a size request.
    public let sizeBytes: Int64?
    /// Source answer size used to reserve the explicit-save materialization peak.
    public let sourceByteCount: Int

    /// Creates a card after the parser or a controlled test has validated its source and name.
    init(id: String, kind: FileCardKind, fileName: String, sizeBytes: Int64? = nil, sourceByteCount: Int = 0) {
        self.id = id
        self.kind = kind
        self.fileName = fileName
        self.sizeBytes = sizeBytes
        self.sourceByteCount = sourceByteCount
    }
}

/// Sanitized user-visible failure category and bounded message.
public struct ErrorNotice: Sendable, Equatable {
    /// Human-safe sanitized message (≤ 1024 chars, no secrets/content echoes).
    public let message: String
    let kind: Kind
    enum Kind: Sendable, Equatable { case http(Int, String?), transport(String), timeout(TimeoutKind) }
    enum TimeoutKind: Sendable, Equatable { case firstByte, idle, total }

    /// Distinguishes a completed-but-limited answer from a failed provider request in the transcript.
    public var isOutputLimitNotice: Bool {
        if case .transport("output-truncated") = kind { return true }
        return false
    }

    /// Exposes only the retry policy needed by the app; validation and provider-auth failures stay corrective.
    public var isRetryable: Bool {
        switch kind {
        case .http(let status, _): status == 429 || (500...599).contains(status)
        case .timeout: true
        case .transport(let category):
            ["request-failed", "connection-failed", "interrupted-stream", "asset-fetch-timeout", "asset-fetch-failed"].contains(category)
        }
    }
}

/// Saveable generated-image bytes and their validated display/file metadata.
/// `data` is the explicit-save payload: preserved original PNG/JPEG/WebP bytes
/// or the in-memory PNG re-encoding used for GIF/HEIC inputs (SAVE-01).
public struct ImagePart: Sendable, Equatable, Hashable {
    /// Maximum validated image bytes accepted by the explicit Save panel.
    public static var maximumSaveBytes: Int { Limits.perAssetMaxBytes }

    /// Validated image bytes retained in RAM until session end or explicit Save.
    public let data: Data
    /// Actual decoded media type, independent of the provider's suggested extension.
    public let mimeType: String
    /// Extension matched to the validated bytes.
    public let fileExtension: String
    /// Pixel dimensions after bounded decoding.
    public let pixelWidth: Int
    /// Pixel dimensions after bounded decoding.
    public let pixelHeight: Int

    /// Creates a validated image part at the decoding boundary.
    init(data: Data, mimeType: String, fileExtension: String, pixelWidth: Int, pixelHeight: Int) {
        self.data = data
        self.mimeType = mimeType
        self.fileExtension = fileExtension
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

/// One thought, answer, generated image or sanitized notice in a message.
public enum MessagePart: Sendable {
    case thought(String)      // merged thought text (grey, collapsible)
    case answer(String)       // merged answer text (markdown-rendered)
    case image(ImagePart)     // inline generated image; bytes remain in RAM until an explicit save
    case error(ErrorNotice)   // sanitized error
}

/// RAM-only turn, transformed attachments and replay snapshot.
/// Message display data exposed to the native chat window; request snapshots remain RAM-only.
public struct Message: Identifiable, Sendable {
    public let id: UUID
    public var role: Role
    /// Ordered renderable content; mutation remains inside the core module.
    public internal(set) var parts: [MessagePart]
    /// Current request lifecycle; mutation remains inside the core module.
    public internal(set) var state: MessageState
    /// For image-generation messages: the prompt. Excluded from chat context.
    var imagePrompt: String?
    /// Internal LLM image-planning turns are visible but excluded from later story/chat context.
    var isImagePreparation = false
    /// Exact user turn required to rebuild a chat request after edits or deletions.
    var originatingUserID: UUID? = nil
    /// Links a local clarification to its exact source turn until the next reply.
    var referenceQuestionSource: UUID? = nil
    /// Attempt-level snapshot for an assistant message; never persisted.
    public internal(set) var requestSnapshot: RequestSnapshot?
    /// Image destination captured with a tool-capable chat attempt; retained only in RAM for explicit replay.
    var imageActionTemplate: RequestSnapshot? = nil
    /// Exact previous generated prompt captured for this action's explicit repeat/replay; RAM only.
    var imageRepeatPrompt: String? = nil
    /// The batch and numbered candidate identify the image even after later loops restart numbering.
    var referenceBatchID: UUID? = nil
    var referenceNumber: Int? = nil
    public internal(set) var similarityScore: Double? = nil

    /// Sent photos in attachment order, excluding text, PDFs and binary files.
    public var photos: [Attachment] { attachments.filter(\.isReferenceImage) }

    /// User-only RAM attachments retained for request context reuse.
    var attachments: [Attachment] = []

    /// Concatenated answer content suitable for the conversation transcript.
    public var answerText: String {
        let answers = parts.compactMap { if case .answer(let text) = $0 { return text } else { return nil } }
        return answers.count == 1 ? answers[0] : answers.joined()
    }
    /// Concatenated thought content suitable for the separate disclosure panel.
    public var thoughtText: String {
        parts.compactMap { if case .thought(let t) = $0 { return t } else { return nil } }.joined()
    }
    /// Last sanitized request failure attached to this message, if any.
    public var error: ErrorNotice? {
        parts.compactMap { if case .error(let e) = $0 { return e } else { return nil } }.last
    }
    /// Whether the captured provider settings explicitly permitted HTTP for user-triggered asset retrieval.
    public var permitsInsecureAssetHTTP: Bool { requestSnapshot?.permitsInsecureAssetHTTP ?? false }
    /// Base endpoint captured for the assistant request; used only to enforce explicit asset transport policy.
    public var providerBaseURL: URL? { requestSnapshot?.baseURL }
    /// Prompt captured for a generated-image user turn, when present.
    public var generatedImagePrompt: String? { imagePrompt }

    /// The exact submitted prompt for an ordinary generation or numbered candidate.
    public var candidatePrompt: String? {
        guard role == .assistant, requestSnapshot?.operationKind == .image,
              case .string(let prompt)? = requestSnapshot?.body["prompt"] else { return nil }
        return prompt
    }
    /// Eligible LLM reply for automatic speech, excluding image planning and generated-image turns.
    public var isSpeakableReply: Bool { role == .assistant && imagePrompt == nil && !isImagePreparation && requestSnapshot?.operationKind != .image }
    /// Captured request kind for controls such as retry and regeneration.
    public var operationKind: OperationKind? { requestSnapshot?.operationKind }
    var hasContent: Bool { !answerText.isEmpty || !thoughtText.isEmpty }
}

// MARK: - Composer

/// Per-chat draft text and RAM attachments; all content is discarded at quit.
public struct ComposerState: Sendable {
    public var text: String
    /// Accepted bounded attachment payloads retained in RAM; mutation remains inside the core module.
    public internal(set) var attachments: [Attachment]
    /// Sanitized per-file failures retained in RAM; mutation remains inside the core module.
    public internal(set) var rejections: [AttachmentRejection]
}

// MARK: - Chats

/// One isolated RAM-only conversation, selection and composer draft.
public struct Chat: Identifiable, Sendable {
    public let id: UUID
    public var title: String
    /// true once the user renamed the chat; auto-naming then stops (STATE-01).
    var manuallyNamed: Bool
    /// nil = not yet connected to a provider (Send disabled, Open Settings).
    public var providerID: UUID?
    public var modelID: String?
    /// Selected image profile; nil retains the legacy primary-profile default for existing in-memory fixtures.
    public var imageProviderID: UUID? = nil
    /// nil = use provider system prompt; "" = explicitly suppressed.
    var systemOverride: String?
    public var messages: [Message]
    public var draft: ComposerState
}

extension Chat {
    /// Show the submitted prompt once under its image. Keep distinct user instructions, queued
    /// requests and orphaned prompt rows when their image has been deleted.
    public var transcriptMessages: [Message] {
        messages.indices.compactMap { index in
            let row = messages[index]
            if row.role == .user, row.state == .completed, let prompt = row.generatedImagePrompt,
               row.answerText == prompt, index + 1 < messages.count,
               messages[index + 1].candidatePrompt == prompt { return nil }
            return row
        }
    }
}

// MARK: - Request snapshot (STATE-06)

/// Typed text or image URL in an internal content value.
enum ContentItem: Sendable, Equatable {
    case text(String)
    case imageUrl(String)
}

/// One role/content pair used by internal request modeling.
struct Turn: Sendable, Equatable {
    var role: Role
    var content: ContentItem
}

/// Resolved optional parameters after precedence and omission.
struct ResolvedParams: Sendable {
    var model: String
    var system: String?
    var n: Int
    var temperature: Double?
    var topP: Double?
    var outputLimitName: String?
    var outputLimitValue: Int?
    var seed: Int?
    var stop: [String]
    var extra: [String: JSONValue]   // merged, non-omitted only
}

/// JSON value kinds; numbers use the bounded precision of Double.
enum JSONValue: Sendable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case null
    case array([JSONValue])
    case object([String: JSONValue])
}

/// Immutable snapshot taken once per send/retry/regeneration.
/// Chat retry reuses the same logical request. Image retry/regeneration changes only a supported seed
/// and the attempt identity. Provider/model/system/other parameters cannot change
/// mid-flight (the UI disables them for the active chat).
public struct RequestSnapshot: Sendable {
    let id: UUID
    let chatID: UUID
    let opToken: UUID
    /// Resolved provider identity shown for this assistant attempt.
    public let providerID: UUID
    /// Resolved model identity shown for this assistant attempt.
    public let modelID: String
    /// Whether the captured API endpoint uses HTTP, permitting matching HTTP assets without a separate opt-in.
    public var permitsInsecureAssetHTTP: Bool { baseURL.scheme?.lowercased() == "http" }
    /// Base endpoint captured for this request, without auth headers or payload details.
    public var providerBaseURL: URL { baseURL }
    let baseURL: URL
    /// Relative operation path appended to `baseURL` (chat or images).
    let operationPath: String
    let headers: [String: String]
    let body: [String: JSONValue]     // fully resolved body
    let thoughtProfile: ThoughtProfile
    let timeouts: Timeouts
    let createdAt: Date
    /// Captured operation classification; replay must not infer image work from endpoint paths.
    let operationKind: OperationKind
    /// Image response protocol captured independently of editable settings.
    let imageAPIFormat: ImageAPIFormat

    /// Original settings used to detect material edits before replay; RAM only.
    let providerConfiguration: ProviderConfig?
    /// Resolution choices captured with an image action so later settings edits cannot change its output size.
    let imageResolutionPolicy: ImageResolutionPolicy?
    /// Batch count captured with the request so later settings edits cannot change admission.
    let imageBatchLimit: Int

    /// Captures all request inputs; optional provenance supports isolated protocol test doubles.
    init(id: UUID, chatID: UUID, opToken: UUID, providerID: UUID, modelID: String,
         baseURL: URL, operationPath: String, headers: [String: String], body: [String: JSONValue],
         thoughtProfile: ThoughtProfile, timeouts: Timeouts, createdAt: Date,
         providerConfiguration: ProviderConfig? = nil, operationKind: OperationKind = .chat,
         imageAPIFormat: ImageAPIFormat = .openAI, imageResolutionPolicy: ImageResolutionPolicy? = nil, imageBatchLimit: Int = 99) {
        self.id = id; self.chatID = chatID; self.opToken = opToken
        self.providerID = providerID; self.modelID = modelID; self.baseURL = baseURL
        self.operationPath = operationPath; self.headers = headers; self.body = body
        self.thoughtProfile = thoughtProfile; self.timeouts = timeouts; self.createdAt = createdAt
        self.providerConfiguration = providerConfiguration; self.operationKind = operationKind
        self.imageAPIFormat = imageAPIFormat; self.imageResolutionPolicy = imageResolutionPolicy
        self.imageBatchLimit = imageBatchLimit
    }

    /// Refuses replay after material provider edits; a display-name edit alone is harmless.
    func matches(_ provider: ProviderConfig) -> Bool {
        guard var original = providerConfiguration else { return providerID == provider.id }
        original.name = provider.name
        return original == provider
    }

    /// Creates a new attempt identity while retaining the exact original logical request.
    func reissued() -> RequestSnapshot {
        RequestSnapshot(id: UUID(), chatID: chatID, opToken: UUID(), providerID: providerID,
            modelID: modelID, baseURL: baseURL, operationPath: operationPath, headers: headers,
            body: body, thoughtProfile: thoughtProfile, timeouts: timeouts, createdAt: Date(),
            providerConfiguration: providerConfiguration, operationKind: operationKind, imageAPIFormat: imageAPIFormat,
            imageResolutionPolicy: imageResolutionPolicy, imageBatchLimit: imageBatchLimit)
    }

    /// Reissues an explicitly requested image attempt with a fresh supported seed and unchanged destination/prompt.
    /// The ordinary exact-copy reissue remains available for chat and protocol-level snapshot checks.
    func reissuedForImageGeneration() -> RequestSnapshot {
        guard operationKind == .image else { return reissued() }
        return RequestSnapshot(id: UUID(), chatID: chatID, opToken: UUID(), providerID: providerID,
            modelID: modelID, baseURL: baseURL, operationPath: operationPath, headers: headers,
            body: ImageGenerationSeed.shared.refreshing(body, format: imageAPIFormat),
            thoughtProfile: thoughtProfile, timeouts: timeouts, createdAt: Date(),
            providerConfiguration: providerConfiguration, operationKind: operationKind, imageAPIFormat: imageAPIFormat,
            imageResolutionPolicy: imageResolutionPolicy, imageBatchLimit: imageBatchLimit)
    }

    /// Fills an explicitly queued image request with its completed LLM prompt while retaining the captured destination.
    func withImagePrompt(_ prompt: String) -> RequestSnapshot {
        precondition(operationKind == .image)
        var values = body
        values["prompt"] = .string(prompt)
        return RequestSnapshot(id: UUID(), chatID: chatID, opToken: UUID(), providerID: providerID,
            modelID: modelID, baseURL: baseURL, operationPath: operationPath, headers: headers,
            body: ImageGenerationSeed.shared.refreshing(values, format: imageAPIFormat),
            thoughtProfile: thoughtProfile, timeouts: timeouts, createdAt: Date(),
            providerConfiguration: providerConfiguration, operationKind: operationKind, imageAPIFormat: imageAPIFormat,
            imageResolutionPolicy: imageResolutionPolicy, imageBatchLimit: imageBatchLimit)
    }

    /// Applies a validated one-action resolution override while retaining captured endpoint and policy state.
    func withImageResolution(_ requestedSize: String?) -> RequestSnapshot? {
        guard operationKind == .image else { return nil }
        guard let imageResolutionPolicy else { return requestedSize == nil ? self : nil }
        guard imageResolutionPolicy.allows(requestedSize, format: imageAPIFormat) else { return nil }
        var values = body
        values.removeValue(forKey: "size")
        values.removeValue(forKey: "width")
        values.removeValue(forKey: "height")
        if let resolvedSize = requestedSize ?? imageResolutionPolicy.defaultSize,
           let dimensions = ImageDimensions(resolvedSize) {
            if imageAPIFormat != .openAI {
                values["width"] = .number(Double(dimensions.width))
                values["height"] = .number(Double(dimensions.height))
            } else {
                values["size"] = .string(dimensions.wireValue)
            }
        }
        return RequestSnapshot(id: UUID(), chatID: chatID, opToken: UUID(), providerID: providerID,
            modelID: modelID, baseURL: baseURL, operationPath: operationPath, headers: headers,
            body: values, thoughtProfile: thoughtProfile, timeouts: timeouts, createdAt: Date(),
            providerConfiguration: providerConfiguration, operationKind: operationKind, imageAPIFormat: imageAPIFormat,
            imageResolutionPolicy: imageResolutionPolicy, imageBatchLimit: imageBatchLimit)
    }

    struct Timeouts: Sendable {
        var firstByte: Double
        var idle: Double
        var total: Double
    }
}

// MARK: - Active task

/// Whether an operation streams chat text or generates an image.
public enum OperationKind: Sendable {
    case chat
    case image
}

/// Identity and target of an active RAM-only operation.
struct ActiveTask: Sendable {
    let opToken: UUID
    let chatID: UUID
    let kind: OperationKind
    let snapshotID: UUID
    /// Assistant message being streamed (chat) or image message (image).
    let targetMessageID: UUID
    let startedAt: Date
}
