// ChatsStore.swift — MainActor-owned, RAM-only conversation state for the
// application. It owns chats, drafts, selections, message state and callback
// validity; OperationEngine alone owns execution and transport lifetime.
import Foundation

/// Store-facing name for a batch of RAM attachments, sanitized rejections and cancellation status.
public typealias AttachmentOutcome = AttachmentProcessingResult

/// Result of a Send, Retry or Regenerate request. Local failures leave the draft intact.
public enum SendResult: Equatable, Sendable {
    case started
    case queued
    case busy
    case noSelection
    case empty
    case localError(String)
}

/// Identity of one admitted user submission and the assistant placeholder reserved for its reply.
public struct TextSubmissionReceipt: Equatable, Sendable {
    /// Local admission result; a queued receipt remains valid until it starts, fails admission or is deleted.
    public let result: SendResult
    /// Stable user message identity retained across FIFO execution and retry.
    public let userMessageID: UUID?
    /// Stable assistant target identity reserved before FIFO execution begins.
    public let assistantMessageID: UUID?

    /// Creates a receipt after the store has accepted or rejected one submission.
    public init(result: SendResult, userMessageID: UUID? = nil, assistantMessageID: UUID? = nil) {
        self.result = result
        self.userMessageID = userMessageID
        self.assistantMessageID = assistantMessageID
    }
}

/// MainActor owner of the ordered RAM-only chat list and per-chat mutable state.
@MainActor
public final class ChatsStore: OperationObserver {
    /// Bounds generated names so the sidebar stays scannable while retaining complete words where possible.
    private static let maximumAutoTitleWords = 5
    private static let maximumAutoTitleCharacters = 36

    /// Ordered in-memory conversations; there is deliberately no persistence path.
    public private(set) var chats: [Chat] = []
    /// Most recent admitted request per chat; numeric metadata only and cleared with the chat/session.
    public private(set) var requestStatistics: [UUID: RequestStatistics] = [:]

    /// Called once after a successful logical task (including its image batch), with monotonic active seconds.
    public var onTaskCompleted: ((TimeInterval) -> Void)?
    /// Task start survives serial image steps; queue waiting time is excluded.
    private var taskStartedUptime: [UUID: TimeInterval] = [:]
    /// Injectable monotonic task clock for deterministic completion-boundary checks.
    var taskUptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    /// Number of pending submissions for this chat, excluding its active request.
    public func queuedRequestCount(chatID: UUID) -> Int { queuedSubmissions.filter { $0.chatID == chatID }.count }

    /// Currently displayed chat, or nil for the Welcome state.
    public private(set) var selectedChatID: UUID?
    /// At most one live handle per chat; the dictionary count is globally capped.
    public private(set) var activeOperations: [UUID: OperationHandle] = [:]
    /// Explains when a draft edit was rejected because the shared session budget had no room.
    public private(set) var memoryBudgetMessage: String?
    /// Side storage for a regeneration answer until success replaces visible history.
    private var regenerationCandidates: [UUID: RegenerationCandidate] = [:]
    /// Captured image destinations awaiting one explicitly requested prompt-writing answer.
    private var pendingImageRequests: [UUID: PendingImageRequest] = [:]
    /// Remaining explicit image attempts, admitted one at a time after the preceding image succeeds.
    private var pendingImageBatches: [UUID: PendingImageBatch] = [:]
    /// FIFO user submissions waiting for this chat or a global execution slot.
    private var queuedSubmissions: [QueuedSubmission] = []
    private var isDrainingQueue = false
    private var cancellationPending: Set<UUID> = []
    public static let maximumQueuedSubmissions = 32
    /// Image bytes delivered once by a terminal outcome, keyed by target message.
    private var completedImageBytesByMessageID: [UUID: Data] = [:]
    /// Next operation generation, starting at zero independently for each chat.
    private var nextGenerations: [UUID: UInt64] = [:]
    /// Retained across deletion so auto-generated Chat N names are not reused.
    private var highestAllocatedChatNumber = "0"
    /// Chats whose first accepted request has already assigned an automatic title.
    private var autoNamedChatIDs: Set<UUID> = []
    /// Current drop owner per chat; late batches cannot replace newer rejection chips.
    private var latestAttachmentDropTokens: [UUID: UUID] = [:]
    /// Drop batches invalidated by Reset while their asynchronous file reads are still finishing.
    private var invalidatedAttachmentDropTokens: Set<UUID> = []
    /// All in-progress drop tokens, including superseded drops that may still finish reading.
    private var activeAttachmentDropTokens: [UUID: Set<UUID>] = [:]
    /// Prevents new work after the app's termination coordinator ends the session.
    private var sessionEnded = false
    /// Retained-payload estimate currently reflected in the shared ledger.
    private var retainedPayloadEstimateBytes: Int64 = 0

    private let requestBuilding: any RequestBuilding
    private let settingsProvider: () -> AppSettings
    private let engine: any OperationEngine
    private let budget: MemoryBudget
    private let attachmentReadChunkObserver: AttachmentProcessor.ReadChunkObserver?

    /// Creates a session store with injected request construction, settings, execution and shared session budget.
    public init(
        requestBuilding: any RequestBuilding,
        settingsProvider: @escaping () -> AppSettings,
        engine: any OperationEngine,
        budget: MemoryBudget = MemoryBudget()
    ) {
        self.requestBuilding = requestBuilding
        self.settingsProvider = settingsProvider
        self.engine = engine
        self.budget = budget
        self.attachmentReadChunkObserver = nil
    }

    /// Creates a store with a deterministic attachment-read observer for concurrency and cancellation tests.
    init(
        requestBuilding: any RequestBuilding,
        settingsProvider: @escaping () -> AppSettings,
        engine: any OperationEngine,
        budget: MemoryBudget,
        attachmentReadChunkObserver: AttachmentProcessor.ReadChunkObserver?
    ) {
        self.requestBuilding = requestBuilding
        self.settingsProvider = settingsProvider
        self.engine = engine
        self.budget = budget
        self.attachmentReadChunkObserver = attachmentReadChunkObserver
    }

    /// Number of currently active chats, useful to expose a global busy indicator.
    var activeOperationCount: Int { activeOperations.count }

    /// Creates, selects and returns a chat with the next non-reused deterministic title.
    /// Inherits the displayed conversation's provider/model/image selections; the first chat uses configured defaults.
    @discardableResult
    public func newChat() -> UUID {
        let settings = settingsProvider()
        let existingMaximum = chats.compactMap { Self.chatNumber(in: $0.title) }.max(by: Self.numberLess) ?? "0"
        let maximum = Self.numberLess(highestAllocatedChatNumber, existingMaximum) ? existingMaximum : highestAllocatedChatNumber
        let number = Self.incrementNumber(maximum)
        highestAllocatedChatNumber = number
        let selection = firstChatSelection(in: settings)
        let previous = selectedChatID.flatMap { selectedID in chats.first { $0.id == selectedID } } ?? chats.last
        let previousSelection = previous.flatMap { chatSelectionValid($0, in: settings) ? $0 : nil }
        let inheritedProviderID = previousSelection?.providerID ?? selection?.providerID
        let inheritedModelID = previousSelection?.modelID ?? selection?.modelID
        let previousImageID = previous?.imageProviderID.flatMap { id in settings.imageProvider(id: id)?.id }
        let chat = Chat(
            id: UUID(), title: "Chat \(number)", manuallyNamed: false,
            providerID: inheritedProviderID, modelID: inheritedModelID,
            imageProviderID: previousImageID ?? settings.resolvedDefaultImageProviderID,
            systemOverride: previous?.systemOverride, messages: [],
            draft: ComposerState(text: "", attachments: [], rejections: [])
        )
        chats.append(chat)
        selectedChatID = chat.id
        _ = refreshRetainedPayloadAccounting()
        return chat.id
    }

    /// Selects an existing chat; unknown IDs leave the current selection unchanged.
    public func select(chatID: UUID) {
        guard chats.contains(where: { $0.id == chatID }) else { return }
        selectedChatID = chatID
    }

    /// Deletes one visible turn, cancelling its active attempt/chain before removal and ignoring late callbacks.
    public func deleteMessage(chatID: UUID, messageID: UUID) {
        guard let location = messageIndex(messageID, in: chatID) else { return }
        if chats[location.chatIndex].messages[location.messageIndex].state == .queued {
            _ = cancelQueuedMessage(chatID: chatID, messageID: messageID)
            return
        }
        if let active = activeOperations[chatID] {
            let targetIndex = chats[location.chatIndex].messages.firstIndex(where: { $0.id == active.targetMessageID }) ??
                regenerationCandidates[chatID].flatMap { candidate in
                    chats[location.chatIndex].messages.firstIndex(where: { $0.id == candidate.originalMessageID })
                }
            let activeUser = targetIndex.flatMap { target in
                chats[location.chatIndex].messages[..<target].last(where: { $0.role == .user })?.id
            }
            if active.targetMessageID == messageID || activeUser == messageID ||
                regenerationCandidates[chatID]?.originalMessageID == messageID {
                stop(chatID: chatID)
            }
        }
        guard let current = chats.firstIndex(where: { $0.id == chatID }) else { return }
        chats[current].messages.removeAll { $0.id == messageID }
        completedImageBytesByMessageID.removeValue(forKey: messageID)
        _ = refreshRetainedPayloadAccounting()
        drainQueuedSubmissions()
    }

    /// Cancels and removes a chat, then selects the next row, previous last row, or Welcome.
    /// The live operation token is invalidated before asking the engine to cancel; retained image bytes for its messages are discarded too.
    public func deleteChat(chatID: UUID) {
        guard let index = chats.firstIndex(where: { $0.id == chatID }) else { return }
        queuedSubmissions.removeAll { $0.chatID == chatID }
        invalidateAndCancelOperation(for: chatID)
        regenerationCandidates.removeValue(forKey: chatID)
        for message in chats[index].messages { completedImageBytesByMessageID.removeValue(forKey: message.id) }
        autoNamedChatIDs.remove(chatID)
        latestAttachmentDropTokens.removeValue(forKey: chatID)
        nextGenerations.removeValue(forKey: chatID)
        taskStartedUptime.removeValue(forKey: chatID)
        requestStatistics.removeValue(forKey: chatID)
        chats.remove(at: index)
        if selectedChatID == chatID {
            if index < chats.count {
                selectedChatID = chats[index].id
            } else {
                selectedChatID = chats.last?.id
            }
        }
        _ = refreshRetainedPayloadAccounting()
    }

    /// Cancels one chat's work and clears its session content while preserving its ID, selection and title policy.
    @discardableResult
    public func resetChat(chatID: UUID) -> Bool {
        guard let index = chats.firstIndex(where: { $0.id == chatID }) else { return false }
        if let tokens = activeAttachmentDropTokens.removeValue(forKey: chatID) {
            invalidatedAttachmentDropTokens.formUnion(tokens)
        }
        latestAttachmentDropTokens.removeValue(forKey: chatID)
        if let candidate = regenerationCandidates[chatID] {
            completedImageBytesByMessageID.removeValue(forKey: candidate.originalMessageID)
            completedImageBytesByMessageID.removeValue(forKey: candidate.candidate.id)
        }
        queuedSubmissions.removeAll { $0.chatID == chatID }
        invalidateAndCancelOperation(for: chatID)
        for message in chats[index].messages { completedImageBytesByMessageID.removeValue(forKey: message.id) }
        chats[index].messages.removeAll()
        chats[index].draft.text = ""
        chats[index].draft.attachments.removeAll()
        chats[index].draft.rejections.removeAll()
        memoryBudgetMessage = nil
        _ = refreshRetainedPayloadAccounting()
        return true
    }

    /// Renames a chat after trimming only for validation; accepted display text is preserved.
    /// Blank names are rejected and successful names permanently disable auto-naming.
    @discardableResult
    public func rename(chatID: UUID, name: String) -> Bool {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let index = chats.firstIndex(where: { $0.id == chatID }) else { return false }
        chats[index].title = name
        chats[index].manuallyNamed = true
        if let usedNumber = Self.chatNumber(in: name) {
            if Self.numberLess(highestAllocatedChatNumber, usedNumber) { highestAllocatedChatNumber = usedNumber }
        }
        return true
    }

    /// Mutates only the selected chat's draft value, preserving draft isolation across chats.
    public func updateDraft(chatID: UUID, _ transform: (inout ComposerState) -> Void) {
        guard let index = chats.firstIndex(where: { $0.id == chatID }) else { return }
        let previous = chats[index].draft
        var candidate = previous
        transform(&candidate)
        guard let previousBytes = Self.payloadBytes(in: previous),
              let candidateBytes = Self.payloadBytes(in: candidate) else {
            memoryBudgetMessage = "This draft edit could not be retained within the session memory limit."
            return
        }
        let delta = candidateBytes - previousBytes
        let (nextEstimate, overflow) = retainedPayloadEstimateBytes.addingReportingOverflow(delta)
        guard !overflow, nextEstimate >= 0 else {
            memoryBudgetMessage = "This draft edit could not be retained within the session memory limit."
            return
        }
        if delta >= 0 {
            guard budget.adjustRetainedPayloadBytes(by: delta) else {
                memoryBudgetMessage = "This draft edit would exceed the session memory limit. Remove retained content and try again."
                return
            }
            retainedPayloadEstimateBytes = nextEstimate
            chats[index].draft = candidate
        } else {
            chats[index].draft = candidate
            guard budget.adjustRetainedPayloadBytes(by: delta) else {
                chats[index].draft = previous
                memoryBudgetMessage = "This draft edit could not be retained within the session memory limit."
                return
            }
            retainedPayloadEstimateBytes = nextEstimate
        }
        memoryBudgetMessage = nil
    }

    /// Removes only the accepted attachment with the given stable identity from the draft (UI-05 chip removal).
    public func removeAttachment(_ attachmentID: UUID, chatID: UUID) {
        updateDraft(chatID: chatID) { $0.attachments.removeAll { $0.id == attachmentID } }
    }

    /// Removes only the rejection with the given stable identity from the draft (UI-05 rejection dismissal).
    public func dismissRejection(_ rejectionID: UUID, chatID: UUID) {
        updateDraft(chatID: chatID) { $0.rejections.removeAll { $0.id == rejectionID } }
    }

    /// Processes dropped URLs, appends completed attachments and lets only the newest drop replace rejections.
    /// MainActor isolation protects the post-await commit; completed accepted items remain committable after cancellation.
    @MainActor
    public func attach(chatID: UUID, urls: [URL]) async -> AttachmentOutcome {
        guard !sessionEnded, chats.contains(where: { $0.id == chatID }) else {
            return AttachmentOutcome(attachments: [], rejections: [], wasCancelled: false)
        }
        guard !urls.isEmpty else {
            return AttachmentOutcome(attachments: [], rejections: [], wasCancelled: false)
        }
        guard !Task.isCancelled else {
            return AttachmentOutcome(attachments: [], rejections: [], wasCancelled: true)
        }

        let dropToken = UUID()
        latestAttachmentDropTokens[chatID] = dropToken
        activeAttachmentDropTokens[chatID, default: []].insert(dropToken)

        let processingReservation: Reservation
        do {
            // Reserve the maximum accepted attachment batch before reads, decode or conversion allocate payloads.
            processingReservation = try await budget.reserve(
                kind: .attachment,
                bytes: Int64(Limits.totalAttachmentBytes)
            )
        } catch {
            activeAttachmentDropTokens[chatID]?.remove(dropToken)
            if activeAttachmentDropTokens[chatID]?.isEmpty == true { activeAttachmentDropTokens.removeValue(forKey: chatID) }
            if latestAttachmentDropTokens[chatID] == dropToken { latestAttachmentDropTokens.removeValue(forKey: chatID) }
            invalidatedAttachmentDropTokens.remove(dropToken)
            if Task.isCancelled {
                return AttachmentOutcome(attachments: [], rejections: [], wasCancelled: true)
            }
            let rejections = urls.map { _ in
                AttachmentRejection(
                    fileName: "Attachment",
                    reason: "The session memory limit is reached. Remove retained content and try again."
                )
            }
            memoryBudgetMessage = "The session memory limit is reached. Remove retained content and try again."
            return AttachmentOutcome(attachments: [], rejections: rejections, wasCancelled: false)
        }
        if invalidatedAttachmentDropTokens.remove(dropToken) != nil || sessionEnded || Task.isCancelled {
            activeAttachmentDropTokens[chatID]?.remove(dropToken)
            if activeAttachmentDropTokens[chatID]?.isEmpty == true { activeAttachmentDropTokens.removeValue(forKey: chatID) }
            await budget.release(processingReservation)
            return AttachmentOutcome(attachments: [], rejections: [], wasCancelled: Task.isCancelled)
        }
        guard let currentInitialIndex = chats.firstIndex(where: { $0.id == chatID }) else {
            activeAttachmentDropTokens[chatID]?.remove(dropToken)
            await budget.release(processingReservation)
            return AttachmentOutcome(attachments: [], rejections: [], wasCancelled: false)
        }
        let existingAttachments = chats[currentInitialIndex].draft.attachments
        let processed = await AttachmentProcessor(afterReadChunk: attachmentReadChunkObserver)
            .process(urls, existingAttachments: existingAttachments)

        // Awaiting permits deletion, session end, and overlapping drops; never resurrect a removed chat or over-admit stale budgets.
        let wasInvalidated = invalidatedAttachmentDropTokens.remove(dropToken) != nil
        activeAttachmentDropTokens[chatID]?.remove(dropToken)
        if activeAttachmentDropTokens[chatID]?.isEmpty == true { activeAttachmentDropTokens.removeValue(forKey: chatID) }
        let replacesCurrentRejections = latestAttachmentDropTokens[chatID] == dropToken
        if replacesCurrentRejections { latestAttachmentDropTokens.removeValue(forKey: chatID) }
        if wasInvalidated {
            await budget.release(processingReservation)
            return AttachmentOutcome(attachments: [], rejections: [], wasCancelled: processed.wasCancelled)
        }
        guard !sessionEnded,
              let currentIndex = chats.firstIndex(where: { $0.id == chatID }) else {
            await budget.release(processingReservation)
            return AttachmentOutcome(attachments: [], rejections: [], wasCancelled: false)
        }
        let currentAttachments = chats[currentIndex].draft.attachments
        var totalSourceBytes: Int64 = 0
        var existingBudgetIsValid = currentAttachments.count <= Limits.maxAttachments
        for attachment in currentAttachments {
            guard attachment.reservedBytes >= 0 else {
                existingBudgetIsValid = false
                break
            }
            let (nextTotal, overflow) = totalSourceBytes.addingReportingOverflow(attachment.reservedBytes)
            guard !overflow, nextTotal <= Int64(Limits.totalAttachmentBytes) else {
                existingBudgetIsValid = false
                break
            }
            totalSourceBytes = nextTotal
        }

        var accepted: [Attachment] = []
        var rejections = processed.rejections
        for attachment in processed.attachments {
            guard existingBudgetIsValid else {
                rejections.append(AttachmentRejection(fileName: attachment.fileName, reason: "The existing attachment budget is unavailable."))
                continue
            }
            guard currentAttachments.count < Limits.maxAttachments,
                  accepted.count < Limits.maxAttachments - currentAttachments.count else {
                rejections.append(AttachmentRejection(fileName: attachment.fileName, reason: "The attachment count limit is reached."))
                continue
            }
            guard attachment.reservedBytes >= 0 else {
                rejections.append(AttachmentRejection(fileName: attachment.fileName, reason: "The attachment size cannot be accounted for safely."))
                continue
            }
            let (nextTotal, overflow) = totalSourceBytes.addingReportingOverflow(attachment.reservedBytes)
            guard !overflow, nextTotal <= Int64(Limits.totalAttachmentBytes) else {
                rejections.append(AttachmentRejection(fileName: attachment.fileName, reason: "The aggregate attachment limit is reached."))
                continue
            }
            chats[currentIndex].draft.attachments.append(attachment)
            guard refreshRetainedPayloadAccounting() else {
                chats[currentIndex].draft.attachments.removeLast()
                rejections.append(AttachmentRejection(
                    fileName: attachment.fileName,
                    reason: "Adding this attachment would exceed the session memory limit. Remove retained content and try again."
                ))
                continue
            }
            accepted.append(attachment)
            totalSourceBytes = nextTotal
        }

        if replacesCurrentRejections {
            chats[currentIndex].draft.rejections = rejections
            _ = refreshRetainedPayloadAccounting()
        }
        await budget.release(processingReservation)
        return AttachmentOutcome(attachments: accepted, rejections: rejections, wasCancelled: processed.wasCancelled)
    }

    /// Changes the provider/model used for subsequent requests without altering active snapshots.
    public func setSelection(chatID: UUID, providerID: UUID?, modelID: String?) {
        guard let index = chats.firstIndex(where: { $0.id == chatID }) else { return }
        chats[index].providerID = providerID
        chats[index].modelID = modelID
    }

    /// Resolves the selected profile by identity; deleted selections never fall back to a different provider.
    public func selectedImageProvider(chatID: UUID) -> ImageProviderConfig? {
        guard let chat = chats.first(where: { $0.id == chatID }) else { return nil }
        return imageProvider(for: chat, settings: settingsProvider())
    }

    /// Updates a chat's image selection only when the identity is configured; nil uses the legacy primary default.
    public func setImageProvider(chatID: UUID, providerID: UUID?) {
        guard let index = chats.firstIndex(where: { $0.id == chatID }),
              providerID == nil || settingsProvider().allImageProviders.contains(where: { $0.id == providerID }) else { return }
        chats[index].imageProviderID = providerID
    }

    /// Resolves legacy nil selections to the configured default while preserving explicit missing identities.
    private func imageProvider(for chat: Chat, settings: AppSettings) -> ImageProviderConfig? {
        if let id = chat.imageProviderID { return settings.imageProvider(id: id) }
        return settings.resolvedDefaultImageProviderID.flatMap { settings.imageProvider(id: $0) }
    }

    /// Builds a normal conversational request with one executable action schema and a captured image destination when available.
    private func buildChatAction(chat: Chat, provider: ProviderConfig, settings: AppSettings) throws -> (RequestSnapshot, RequestSnapshot?, String?) {
        var requestChat = chat
        // Explicit vector/SVG requests are source generation tasks, never raster-provider actions.
        let instruction = chat.messages.last(where: { $0.role == .user })?.answerText ?? chat.draft.text
        if isVectorSourceRequest(instruction) {
            requestChat.systemOverride = (chat.systemOverride ?? provider.systemPrompt) +
                "\nFor vector images, return SVG source in an svg code block. Do not delegate vector generation to an image provider."
            return (try requestBuilding.buildChatRequest(chat: requestChat, provider: provider, settings: settings), nil, nil)
        }
        var template: RequestSnapshot?
        let previousImage = chat.messages.last(where: {
            $0.role == .assistant && $0.state == .completed && $0.imagePrompt != nil &&
            $0.parts.contains { if case .image = $0 { return true }; return false }
        })
        if provider.imageActionMode != .disabled, let previousImage, let prompt = previousImage.imagePrompt,
           let imageIndex = requestChat.messages.firstIndex(where: { $0.id == previousImage.id }) {
            // Keep the image event at its real chronological position; text-only planning output remains excluded.
            let encoded = (try? JsonHelpers.data(from: .object(["prompt": .string(prompt)]))) ?? Data()
            requestChat.messages[imageIndex].parts = [.answer("Previous generated image metadata: " + String(decoding: encoded, as: UTF8.self))]
            requestChat.messages[imageIndex].imagePrompt = nil
            requestChat.messages[imageIndex].isImagePreparation = false
            requestChat.messages[imageIndex].requestSnapshot = nil
        }
        if provider.imageActionMode != .disabled, let imageProvider = imageProvider(for: chat, settings: settings),
           ConfigValidator.validateImageProvider(imageProvider).isEmpty {
            template = try requestBuilding.buildImageRequest(chatID: chat.id, prompt: "Pending image action",
                size: imageProvider.defaultSize, imageProvider: imageProvider, settings: settings)
            if let captured = template { template = captured.withActionBody(captured.body, imageBatchLimit: settings.imageBatchLimit) }
            // Behavioral instructions are editable; only the response protocol and tool schema are supplied by code.
            let lastCompleted = chat.messages.last(where: {
                $0.role == .assistant && $0.state == .completed && !$0.isImagePreparation &&
                (!$0.answerText.isEmpty || $0.parts.contains { if case .image = $0 { return true }; return false })
            })
            let contextState = previousImage == nil ? "" : "Image context state: {\"previous_image_available\":true,\"last_completed_operation\":\"" +
                (lastCompleted?.imagePrompt == nil ? "chat" : "image") + "\"}"
            requestChat.systemOverride = [chat.systemOverride ?? provider.systemPrompt, settings.imagePromptInstructions,
                settings.imageVariationInstructions, settings.imageActionInstructionsForRequest,
                "Current application image batch limit: 1–\(settings.imageBatchLimit) images per request. This live setting supersedes older numeric limits in saved instructions or earlier conversation. For multiple images, use one ordered generate_images batch for the entire request, including different prompts; do not split it into independent actions.", contextState,
                provider.imageActionMode == .structured ? "Response protocol: structured JSON action envelope." :
                    "Response protocol: native tool calling or normal text."].filter { !$0.isEmpty }.joined(separator: "\n\n")
        }
        let built = try requestBuilding.buildChatRequest(chat: requestChat, provider: provider, settings: settings)
        var body = built.body
        if template != nil, provider.imageActionMode == .nativeTools {
            body["tools"] = .array([ImageActionPlan.tool(maximumCount: settings.imageBatchLimit)])
            body["tool_choice"] = .string("auto")
        }
        return (built.withActionBody(body, imageBatchLimit: settings.imageBatchLimit), template, previousImage?.imagePrompt)
    }

    /// Starts chat, `/imagine`, or an explicit conversational image request, preserving drafts on local/busy failure.
    public func send(chatID: UUID) -> SendResult {
        if activeOperations[chatID] != nil || cancellationPending.contains(chatID) || activeOperations.count >= Limits.maxConcurrentOperations {
            return enqueueSubmission(chatID: chatID)
        }
        return sendImmediately(chatID: chatID)
    }

    /// Submits the current composer through the ordinary FIFO path and returns its stable message identities.
    public func sendWithReceipt(chatID: UUID) -> TextSubmissionReceipt {
        guard let chat = chats.first(where: { $0.id == chatID }) else {
            return TextSubmissionReceipt(result: .localError("The chat no longer exists."))
        }
        let text = chat.draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !chat.draft.attachments.isEmpty else {
            return TextSubmissionReceipt(result: .empty)
        }
        if text.lowercased().hasPrefix("/imagine"), !isVectorSourceRequest(text) {
            let result = send(chatID: chatID)
            return TextSubmissionReceipt(result: result)
        }
        if activeOperations[chatID] != nil || cancellationPending.contains(chatID) ||
            activeOperations.count >= Limits.maxConcurrentOperations {
            return enqueueSubmissionWithReceipt(chatID: chatID)
        }
        return sendImmediatelyWithReceipt(chatID: chatID)
    }

    /// Submits one recognized voice turn as text without reading, clearing or swapping the composer.
    public func submitText(chatID: UUID, text: String) -> TextSubmissionReceipt {
        guard !sessionEnded, chats.contains(where: { $0.id == chatID }) else {
            return TextSubmissionReceipt(result: .localError("The chat no longer exists or this session has ended."))
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return TextSubmissionReceipt(result: .empty)
        }
        guard text.utf8.count <= AudioLimits.transcriptionTextMaxBytes else {
            return TextSubmissionReceipt(result: .localError("The recognized text exceeds the 64 KiB audio transcript limit."))
        }
        let draft = ComposerState(text: text, attachments: [], rejections: [])
        if activeOperations[chatID] != nil || cancellationPending.contains(chatID) ||
            activeOperations.count >= Limits.maxConcurrentOperations {
            return enqueueSubmissionWithReceipt(chatID: chatID, draftOverride: draft,
                                                preserveComposer: true, allowsImageCommand: false)
        }
        return sendImmediatelyWithReceipt(
            chatID: chatID, draftOverride: draft, preserveComposer: true, allowsImageCommand: false
        )
    }

    /// Builds against captured settings when a queued submission reaches the head of its chat.
    private func sendImmediately(chatID: UUID, settingsOverride: AppSettings? = nil, userMessageID: UUID? = nil) -> SendResult {
        sendImmediatelyWithReceipt(chatID: chatID, settingsOverride: settingsOverride, userMessageID: userMessageID).result
    }

    /// Builds one submission and retains the fixed user and assistant identities in its receipt.
    private func sendImmediatelyWithReceipt(
        chatID: UUID,
        settingsOverride: AppSettings? = nil,
        userMessageID: UUID? = nil,
        assistantMessageID: UUID? = nil,
        draftOverride: ComposerState? = nil,
        preserveComposer: Bool = false,
        allowsImageCommand: Bool = true
    ) -> TextSubmissionReceipt {
        guard !sessionEnded else { return TextSubmissionReceipt(result: .localError("This session has ended.")) }
        guard let index = chats.firstIndex(where: { $0.id == chatID }) else {
            return TextSubmissionReceipt(result: .localError("The chat no longer exists."))
        }
        guard activeOperations[chatID] == nil,
              activeOperations.count < Limits.maxConcurrentOperations else {
            return TextSubmissionReceipt(result: .busy)
        }

        let chat = chats[index]
        let draft = draftOverride ?? chat.draft
        let trimmedText = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if allowsImageCommand {
            let question = chat.messages.last { $0.state != .queued }?.referenceQuestionSource
            let previous = draft.attachments.isEmpty ? chat.messages.first { $0.id == question } : nil
            var request = draft
            if let previous {
                request.text = previous.answerText + "\n" + trimmedText
                request.attachments = previous.attachments
            }
            if request.attachments.contains(where: { $0.isReferenceImage }) {
                switch ReferenceMatch.intent(trimmedText, answering: previous != nil) {
                case .ordinary: break
                case .clarify:
                    let user = Message(id: userMessageID ?? UUID(), role: .user, parts: [.answer(request.text)],
                                       state: .completed, isImagePreparation: true, attachments: request.attachments)
                    let question = "Should I recreate this photo once or refine it in a loop? Reply “once” or give a count, for example “40 turns”. The selected vision model will see the original and each generated image."
                    let reply = Message(id: assistantMessageID ?? UUID(), role: .assistant, parts: [.answer(question)],
                                        state: .completed, isImagePreparation: true, referenceQuestionSource: user.id)
                    insertActiveMessages([user, reply], chatIndex: index)
                    chats[index].draft = ComposerState(text: "", attachments: [], rejections: [])
                    guard refreshRetainedPayloadAccounting() else {
                        chats[index] = chat
                        return TextSubmissionReceipt(result: .localError("Insufficient memory to retain the reference."))
                    }
                    return TextSubmissionReceipt(result: .started)
                case .run(let turns):
                    return TextSubmissionReceipt(result: beginReference(chat: chat, draft: request,
                        settings: settingsOverride ?? settingsProvider(), turns: turns, userID: userMessageID, assistantID: assistantMessageID))
                }
            }
        }
        if allowsImageCommand, trimmedText.lowercased().hasPrefix("/imagine"), !isVectorSourceRequest(trimmedText) {
            let prompt = String(trimmedText.dropFirst("/imagine".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !prompt.isEmpty else { return TextSubmissionReceipt(result: .empty) }
            let settings = settingsOverride ?? settingsProvider()
            let result = generateImage(chatID: chatID, size: imageProvider(for: chat, settings: settings)?.defaultSize,
                                       settings: settings, prompt: prompt)
            return TextSubmissionReceipt(result: result)
        }
        guard !trimmedText.isEmpty || !draft.attachments.isEmpty else { return TextSubmissionReceipt(result: .empty) }

        let settings = settingsOverride ?? settingsProvider()
        guard chatSelectionValid(chat, in: settings),
              let providerID = chat.providerID,
              let provider = settings.providers.first(where: { $0.id == providerID }) else {
            return TextSubmissionReceipt(result: .noSelection)
        }
        let requestBuildReservation: Reservation
        do {
            requestBuildReservation = try budget.reserveRequestBuildPeak(vision: draft.attachments.contains(where: { $0.isReferenceImage }) || chat.messages.contains { !$0.isImagePreparation && !$0.photos.isEmpty })
        } catch {
            return TextSubmissionReceipt(result: .localError("There is not enough session memory to prepare this request. Remove retained content and try again."))
        }
        defer { budget.releaseRequestBuildPeak(requestBuildReservation) }

        // The sent user turn is part of serialized context, so construct against a value copy and
        // commit only after request building succeeds; ordinary chat input remains unchanged.
        var userMessage = Message(
            id: userMessageID ?? UUID(), role: .user, parts: [.answer(draft.text)], state: .completed,
            imagePrompt: nil, requestSnapshot: nil,
            attachments: draft.attachments
        )
        var requestChat = chat
        requestChat.messages.append(userMessage)
        let snapshot: RequestSnapshot
        let imageTemplate: RequestSnapshot?
        let repeatPrompt: String?
        do { (snapshot, imageTemplate, repeatPrompt) = try buildChatAction(chat: requestChat, provider: provider, settings: settings) }
        catch { return TextSubmissionReceipt(result: .localError(error.localizedDescription)) }
        var encodedBody: Data
        do {
            encodedBody = try RequestBuilder().encode(snapshot.body)
        } catch {
            return TextSubmissionReceipt(result: .localError("The encoded request could not be checked against the 10 MiB request limit."))
        }
        let encodedBodyBytes = encodedBody.count
        encodedBody.removeAll(keepingCapacity: false)
        guard encodedBodyBytes <= Limits.requestBodyMaxBytes else {
            return TextSubmissionReceipt(result: .localError("The encoded request exceeds the 10 MiB request limit. Shorten the text or remove attachments."))
        }
        var assistant = makeAssistantPlaceholder(snapshot: snapshot, id: assistantMessageID ?? UUID())
        assistant.imageActionTemplate = imageTemplate
        assistant.originatingUserID = userMessage.id
        assistant.imageRepeatPrompt = repeatPrompt
        let previousChat = chats[index]
        userMessage.requestSnapshot = snapshot
        VisionBudget.recordDelivery(snapshot, on: &userMessage)
        insertActiveMessages([userMessage, assistant], chatIndex: index)
        if !preserveComposer {
            chats[index].draft.text = ""
            chats[index].draft.attachments = []
        }
        if let imageTemplate {
            pendingImageRequests[chatID] = PendingImageRequest(sourceMessageID: assistant.id, template: imageTemplate,
                                                              mode: provider.imageActionMode, repeatPrompt: repeatPrompt)
        }
        guard startOperation(
            chatID: chatID, snapshot: snapshot, targetMessageID: assistant.id, kind: .chat,
            releasingRequestBuildReservation: requestBuildReservation
        ) else {
            pendingImageRequests.removeValue(forKey: chatID)
            chats[index] = previousChat
            _ = refreshRetainedPayloadAccounting()
            return TextSubmissionReceipt(result: .localError("This request would exceed the session memory limit. Remove retained content and try again."))
        }
        return TextSubmissionReceipt(result: .started, userMessageID: userMessage.id, assistantMessageID: assistant.id)
    }

    /// Removes only an unstarted submission and its visible Queued turn; active work is untouched.
    @discardableResult
    public func cancelQueuedMessage(chatID: UUID, messageID: UUID) -> Bool {
        guard let position = queuedSubmissions.firstIndex(where: { $0.chatID == chatID && $0.messageID == messageID }),
              let chatIndex = chats.firstIndex(where: { $0.id == chatID }) else { return false }
        queuedSubmissions.remove(at: position)
        chats[chatIndex].messages.removeAll { $0.id == messageID && $0.state == .queued }
        _ = refreshRetainedPayloadAccounting()
        return true
    }

    /// Captures a validated destination and draft in bounded RAM, without requiring an unfinished prior answer yet.
    private func enqueueSubmission(chatID: UUID, directImagePrompt: String? = nil,
                                   size: String? = nil, consumeDraft: Bool = true) -> SendResult {
        enqueueSubmissionWithReceipt(chatID: chatID, directImagePrompt: directImagePrompt,
                                     size: size, consumeDraft: consumeDraft).result
    }

    /// Captures one bounded FIFO item and returns its stable user and assistant identities.
    private func enqueueSubmissionWithReceipt(
        chatID: UUID,
        directImagePrompt: String? = nil,
        size: String? = nil,
        consumeDraft: Bool = true,
        draftOverride: ComposerState? = nil,
        preserveComposer: Bool = false,
        allowsImageCommand: Bool = true
    ) -> TextSubmissionReceipt {
        guard !sessionEnded, let index = chats.firstIndex(where: { $0.id == chatID }) else {
            return TextSubmissionReceipt(result: .localError("The chat no longer exists or this session has ended."))
        }
        guard queuedSubmissions.count < Self.maximumQueuedSubmissions else {
            return TextSubmissionReceipt(result: .localError("The queue is full. Remove a queued task before adding another."))
        }
        let chat = chats[index]
        let settings = settingsProvider()
        let draft = directImagePrompt.map { ComposerState(text: $0, attachments: [], rejections: []) } ?? draftOverride ?? chat.draft
        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !draft.attachments.isEmpty else { return TextSubmissionReceipt(result: .empty) }
        let reservation: Reservation
        do { reservation = try budget.reserveRequestBuildPeak(vision: draft.attachments.contains(where: { $0.isReferenceImage })) }
        catch { return TextSubmissionReceipt(result: .localError("There is not enough session memory to queue this request.")) }
        defer { budget.releaseRequestBuildPeak(reservation) }
        let id = UUID()
        let snapshot: RequestSnapshot
        let settingsBytes: Int64
        do {
            let isImageCommand = allowsImageCommand && text.lowercased().hasPrefix("/imagine")
            if directImagePrompt != nil || isImageCommand {
                guard let provider = imageProvider(for: chat, settings: settings),
                      ConfigValidator.validateImageProvider(provider).isEmpty else {
                    return TextSubmissionReceipt(result: .localError("Configure an image provider before queuing this request."))
                }
            }
            if let directImagePrompt, let provider = imageProvider(for: chat, settings: settings) {
                snapshot = try requestBuilding.buildImageRequest(chatID: chatID, prompt: directImagePrompt,
                    size: size ?? provider.defaultSize, imageProvider: provider, settings: settings)
            } else {
                guard let provider = settings.providers.first(where: { $0.id == chat.providerID }) else {
                    return TextSubmissionReceipt(result: .noSelection)
                }
                var preview = chat
                preview.messages = [Message(id: id, role: .user, parts: [.answer(draft.text)], state: .completed,
                                            attachments: draft.attachments)]
                snapshot = try requestBuilding.buildChatRequest(chat: preview, provider: provider, settings: settings)
            }
            settingsBytes = Int64(try JSONEncoder().encode(settings).count)
        } catch { return TextSubmissionReceipt(result: .localError(error.localizedDescription)) }
        let isImageCommand = allowsImageCommand && text.lowercased().hasPrefix("/imagine")
        let assistantMessageID = directImagePrompt == nil && !isImageCommand ? UUID() : nil
        let submission = QueuedSubmission(chatID: chatID, messageID: id, draft: draft, settings: settings,
            settingsBytes: settingsBytes, providerID: chat.providerID, modelID: chat.modelID,
            imageProviderID: chat.imageProviderID, systemOverride: chat.systemOverride,
            directImagePrompt: directImagePrompt, size: size, assistantMessageID: assistantMessageID,
            preserveComposer: preserveComposer, allowsImageCommand: allowsImageCommand)
        let previous = chats[index]
        queuedSubmissions.append(submission)
        chats[index].messages.append(Message(id: id, role: .user, parts: [.answer(draft.text)], state: .queued,
            imagePrompt: directImagePrompt, requestSnapshot: snapshot, attachments: draft.attachments))
        if consumeDraft && !preserveComposer {
            chats[index].draft.text = ""
            if directImagePrompt == nil { chats[index].draft.attachments = [] }
        }
        guard refreshRetainedPayloadAccounting() else {
            queuedSubmissions.removeLast()
            chats[index] = previous
            _ = refreshRetainedPayloadAccounting()
            return TextSubmissionReceipt(result: .localError("The queued request would exceed the session memory limit."))
        }
        return TextSubmissionReceipt(result: .queued, userMessageID: id, assistantMessageID: assistantMessageID)
    }

    /// Inserts active replies before pending turns so queued work stays visibly below the currently executing task.
    private func insertActiveMessages(_ messages: [Message], chatIndex: Int) {
        let position = chats[chatIndex].messages.firstIndex(where: { $0.state == .queued }) ?? chats[chatIndex].messages.endIndex
        chats[chatIndex].messages.insert(contentsOf: messages, at: position)
    }

    /// Starts FIFO submissions whose chat and global slot are free, rebuilding context only after prior results finish.
    private func drainQueuedSubmissions() {
        guard !sessionEnded, !isDrainingQueue else { return }
        isDrainingQueue = true
        defer { isDrainingQueue = false }
        while activeOperations.count < Limits.maxConcurrentOperations,
              let position = queuedSubmissions.firstIndex(where: { activeOperations[$0.chatID] == nil && !cancellationPending.contains($0.chatID) }) {
            let submission = queuedSubmissions.remove(at: position)
            guard let index = chats.firstIndex(where: { $0.id == submission.chatID }),
                  let messageIndex = chats[index].messages.firstIndex(where: { $0.id == submission.messageID }) else { continue }
            let queuedMessage = chats[index].messages.remove(at: messageIndex)
            let currentDraft = chats[index].draft
            let selection = (chats[index].providerID, chats[index].modelID, chats[index].imageProviderID, chats[index].systemOverride)
            if !submission.preserveComposer { chats[index].draft = submission.draft }
            chats[index].providerID = submission.providerID
            chats[index].modelID = submission.modelID
            chats[index].imageProviderID = submission.imageProviderID
            chats[index].systemOverride = submission.systemOverride
            let result: SendResult
            if let prompt = submission.directImagePrompt {
                result = generateImage(chatID: submission.chatID, size: submission.size, settings: submission.settings,
                                       prompt: prompt, preserveDraft: true)
            } else {
                result = sendImmediatelyWithReceipt(
                    chatID: submission.chatID, settingsOverride: submission.settings,
                    userMessageID: submission.messageID, assistantMessageID: submission.assistantMessageID,
                    draftOverride: submission.preserveComposer ? submission.draft : nil,
                    preserveComposer: submission.preserveComposer,
                    allowsImageCommand: submission.allowsImageCommand
                ).result
            }
            if result == .started {
                requestStatistics[submission.chatID]?.startedUptime = submission.submittedUptime
            }
            guard let restored = chats.firstIndex(where: { $0.id == submission.chatID }) else { continue }
            chats[restored].draft = currentDraft
            chats[restored].providerID = selection.0; chats[restored].modelID = selection.1
            chats[restored].imageProviderID = selection.2; chats[restored].systemOverride = selection.3
            if result != .started {
                var failed = queuedMessage
                failed.state = .failed
                let explanation: String
                if case .localError(let error) = result { explanation = error }
                else { explanation = "The queued request could not start. Review its provider settings and try again." }
                failed.parts.append(.error(ErrorNotice(message: explanation, kind: .transport("queue-admission"))))
                insertActiveMessages([failed], chatIndex: restored)
            }
            _ = refreshRetainedPayloadAccounting()
        }
    }

    /// Identifies a successful answer eligible for an explicit description reference.
    private static func isCompleted(_ state: MessageState) -> Bool {
        if case .completed = state { return true }
        return false
    }

    /// Starts a captured vision session and consumes the photo only after both routes validate.
    private func beginReference(chat: Chat, draft: ComposerState, settings: AppSettings, turns: Int,
                                userID: UUID?, assistantID: UUID?) -> SendResult {
        guard draft.attachments.count == 1, let source = draft.attachments.first, source.isReferenceImage else {
            return .localError("Attach exactly one reference photo to start a recreation loop.")
        }
        guard (1...min(99, settings.imageBatchLimit)).contains(turns) else {
            return .localError("Choose 1–\(settings.imageBatchLimit) turns or change the image batch limit in Settings.")
        }
        guard chatSelectionValid(chat, in: settings), let model = chat.modelID,
              var provider = settings.providers.first(where: { $0.id == chat.providerID }) else { return .noSelection }
        guard let image = imageProvider(for: chat, settings: settings), ConfigValidator.validateImageProvider(image).isEmpty else {
            return .localError("Configure an image provider for photo recreation.")
        }
        provider.imageActionMode = .disabled
        provider.systemPrompt = chat.systemOverride ?? provider.systemPrompt
        let match = ReferenceMatch(source: source, instructions: draft.text, limit: turns,
                                   provider: provider, model: model, globalPrompt: settings.globalSystemPrompt)
        do {
            let reservation = try budget.reserveRequestBuildPeak(vision: true)
            defer { budget.releaseRequestBuildPeak(reservation) }
            let template = try requestBuilding.buildImageRequest(chatID: chat.id, prompt: "Reference analysis",
                size: image.defaultSize, imageProvider: image, settings: settings)
            let user = Message(id: userID ?? UUID(), role: .user, parts: [.answer(draft.text)], state: .completed,
                               isImagePreparation: true, attachments: [source])
            try startVision(chatID: chat.id, match: match, template: template, candidate: nil,
                            user: user, assistantID: assistantID, reservation: reservation)
            return .started
        } catch let error as RequestBuildError { return .localError(error.localizedDescription) }
        catch { return .localError("Insufficient session memory for photo recreation.") }
    }

    /// Retains vision payloads only during inference, avoiding a pair of saved data URLs per turn.
    private func startVision(chatID: UUID, match: ReferenceMatch, template: RequestSnapshot, candidate: ImagePart?,
                             user: Message? = nil, assistantID: UUID? = nil, reservation: Reservation) throws {
        guard let index = chats.firstIndex(where: { $0.id == chatID }) else { throw RequestBuildError.invalidSettings }
        let snapshot = try match.request(chatID: chatID, candidate: candidate, builder: requestBuilding)
        let previous = chats[index]
        let label = match.round == 0 ? "Studying the reference…" : "Comparing #\(match.round) with the reference…"
        let assistant = Message(id: assistantID ?? UUID(), role: .assistant, parts: [.answer(label)], state: .sending,
                                isImagePreparation: true)
        if var user {
            user.referenceBatchID = match.id
            VisionBudget.recordDelivery(snapshot, on: &user)
            insertActiveMessages([user], chatIndex: index)
            chats[index].draft = ComposerState(text: "", attachments: [], rejections: [])
        }
        insertActiveMessages([assistant], chatIndex: index)
        pendingImageBatches[chatID] = PendingImageBatch(targetMessageID: assistant.id, template: template,
            prompts: [], startedUptime: taskStartedUptime[chatID] ?? taskUptime(), match: match)
        guard startOperation(chatID: chatID, snapshot: snapshot, targetMessageID: assistant.id, kind: .chat,
                             releasingRequestBuildReservation: reservation) else {
            pendingImageBatches.removeValue(forKey: chatID)
            chats[index] = previous
            _ = refreshRetainedPayloadAccounting()
            throw RequestBuildError.invalidSettings
        }
    }

    /// Alternates generation and comparison. One malformed judgment may be retried without generating a duplicate.
    private func advanceReference(_ pending: PendingImageBatch, match initial: ReferenceMatch, handle: OperationHandle) {
        let id = handle.chatID
        guard let location = messageIndex(handle.targetMessageID, in: id) else { return }
        let ci = location.chatIndex, mi = location.messageIndex
        var match = initial
        var failure = "Could not continue photo recreation. Check the vision model, context and session memory."
        do {
            let reservation = try budget.reserveRequestBuildPeak(vision: handle.kind == .image || !match.repairing)
            defer { budget.releaseRequestBuildPeak(reservation) }
            if handle.kind == .image {
                guard case .image(let image)? = chats[ci].messages[mi].parts.last else { throw RequestBuildError.invalidSettings }
                match.candidateID = handle.targetMessageID
                try startVision(chatID: id, match: match, template: pending.template, candidate: image, reservation: reservation)
                return
            }
            guard let label = match.accept() else {
                failure = "The vision model did not return a valid review. Check image support and output limits."
                chats[ci].messages[mi].parts = []
                guard !match.repairing else { throw RequestBuildError.invalidSettings }
                match.repairing = true
                match.response = ""
                var candidate: ImagePart?
                if match.round > 0 {
                    guard let message = chats[ci].messages.first(where: { $0.id == match.candidateID }),
                          case .image(let image)? = message.parts.last else { throw RequestBuildError.invalidSettings }
                    candidate = image
                }
                chats[ci].messages[mi].parts = [.answer("Retrying visual analysis…")]
                try startVision(chatID: id, match: match, template: pending.template, candidate: candidate, reservation: reservation)
                return
            }
            if let candidate = match.candidateID,
               let index = chats[ci].messages.firstIndex(where: { $0.id == candidate }) {
                chats[ci].messages[index].similarityScore = match.ranking.first { $0.round == match.round }?.score
            }
            chats[ci].messages[mi].parts = [.answer(label)]
            guard refreshRetainedPayloadAccounting() else {
                chats[ci].messages[mi].parts = []
                throw RequestBuildError.invalidSettings
            }
            guard match.round < match.limit else { return }
            match.round += 1
            let snapshot = pending.template.withImagePrompt(match.prompt)
            guard try RequestBuilder().encode(snapshot.body).count <= Limits.requestBodyMaxBytes else {
                throw RequestBuildError.invalidSettings
            }
            let result = admitImage(chatID: id, snapshot: snapshot, prompt: match.prompt, preserveDraft: true,
                                    reservation: reservation, includePromptTurn: false,
                                    batchStartedUptime: pending.startedUptime, match: match)
            guard result == .started else { throw RequestBuildError.invalidSettings }
        } catch {
            if let build = error as? RequestBuildError, case .contextBudgetExceeded = build { failure = build.localizedDescription }
            appendRegenerationNotice(ErrorNotice(message: failure, kind: .transport("reference")), to: handle.targetMessageID, in: id)
            requestStatistics[id]?.finish("Failed")
            _ = refreshRetainedPayloadAccounting()
        }
    }

    /// Validates and starts image generation; it clears text only after admission, leaving attachment chips pending.
    public func generateImage(chatID: UUID, size: String?) -> SendResult {
        generateImage(chatID: chatID, size: size, settings: settingsProvider())
    }

    /// Generates from exactly the explicitly selected text without consuming or replacing the pending composer draft.
    public func generateImage(chatID: UUID, prompt: String, size: String? = nil) -> SendResult {
        let settings = settingsProvider()
        guard let chat = chats.first(where: { $0.id == chatID }) else {
            return .localError("The chat no longer exists.")
        }
        return generateImage(chatID: chatID, size: size ?? imageProvider(for: chat, settings: settings)?.defaultSize,
                             settings: settings, prompt: prompt, preserveDraft: true)
    }

    /// Uses one captured settings value so command routing and request construction cannot disagree.
    private func generateImage(chatID: UUID, size: String?, settings: AppSettings, prompt suppliedPrompt: String? = nil,
                               userText: String? = nil, preserveDraft: Bool = false) -> SendResult {
        guard !sessionEnded else { return .localError("This session has ended.") }
        guard let chatIndex = chats.firstIndex(where: { $0.id == chatID }) else {
            return .localError("The chat no longer exists.")
        }
        if activeOperations[chatID] != nil || cancellationPending.contains(chatID) || activeOperations.count >= Limits.maxConcurrentOperations {
            return enqueueSubmission(chatID: chatID, directImagePrompt: suppliedPrompt ?? chats[chatIndex].draft.text,
                                     size: size, consumeDraft: !preserveDraft)
        }
        let prompt = preserveDraft ? (suppliedPrompt ?? "") :
            (suppliedPrompt ?? chats[chatIndex].draft.text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .empty }
        guard let imageProvider = imageProvider(for: chats[chatIndex], settings: settings),
              ConfigValidator.validateImageProvider(imageProvider).isEmpty else {
            return .localError("The image provider is not configured or is invalid.")
        }
        let requestBuildReservation: Reservation
        do {
            requestBuildReservation = try budget.reserveRequestBuildPeak()
        } catch {
            return .localError("There is not enough session memory to prepare this image request. Remove retained content and try again.")
        }
        defer { budget.releaseRequestBuildPeak(requestBuildReservation) }

        let snapshot: RequestSnapshot
        do {
            snapshot = try requestBuilding.buildImageRequest(
                chatID: chatID, prompt: prompt, size: size,
                imageProvider: imageProvider, settings: settings
            )
        } catch {
            return .localError("The image request could not be built from the current settings.")
        }

        return admitImage(chatID: chatID, snapshot: snapshot, prompt: prompt, userText: userText,
                          preserveDraft: preserveDraft, reservation: requestBuildReservation)
    }

    /// Admits a prepared image snapshot without rebuilding its captured endpoint or consuming a newer draft.
    private func admitImage(chatID: UUID, snapshot: RequestSnapshot, prompt: String, userText: String? = nil,
                            preserveDraft: Bool, reservation: Reservation, remainingPrompts: [String] = [],
                            includePromptTurn: Bool = true, batchStartedUptime: TimeInterval? = nil, match: ReferenceMatch? = nil) -> SendResult {
        guard let chatIndex = chats.firstIndex(where: { $0.id == chatID }) else {
            return .localError("The chat no longer exists.")
        }
        // Both image turns are excluded from later chat context by imagePrompt; attachments intentionally remain in the draft.
        let userMessage = Message(
            id: UUID(), role: .user, parts: [.answer(userText ?? prompt)], state: .completed,
            imagePrompt: prompt, requestSnapshot: snapshot, attachments: []
        )
        var assistant = makeAssistantPlaceholder(snapshot: snapshot, imagePrompt: prompt)
        if let match {
            assistant.referenceBatchID = match.id
            assistant.referenceNumber = match.round
            assistant.parts = [.answer("Image #\(match.round) of \(match.limit)")]
        }
        let previousChat = chats[chatIndex]
        insertActiveMessages(includePromptTurn ? [userMessage, assistant] : [assistant], chatIndex: chatIndex)
        let previousTaskStart = taskStartedUptime[chatID]
        let batchStart = batchStartedUptime ?? previousTaskStart ?? taskUptime()
        taskStartedUptime[chatID] = batchStart
        if !remainingPrompts.isEmpty || match != nil {
            pendingImageBatches[chatID] = PendingImageBatch(targetMessageID: assistant.id, template: snapshot,
                                                         prompts: remainingPrompts, startedUptime: batchStart, match: match)
        }
        if !preserveDraft { chats[chatIndex].draft.text = "" }
        guard startOperation(
            chatID: chatID, snapshot: snapshot, targetMessageID: assistant.id, kind: .image,
            releasingRequestBuildReservation: reservation
        ) else {
            pendingImageBatches.removeValue(forKey: chatID)
            taskStartedUptime[chatID] = previousTaskStart
            chats[chatIndex] = previousChat
            _ = refreshRetainedPayloadAccounting()
            return .localError("This image request would exceed the session memory limit. Remove retained content and try again.")
        }
        return .started
    }

    /// Stops only this chat's active operation, retaining normal partial output as stopped.
    /// A regeneration candidate is discarded and leaves the prior result visible with a notice.
    public func stop(chatID: UUID) {
        taskStartedUptime.removeValue(forKey: chatID)
        pendingImageRequests.removeValue(forKey: chatID)
        pendingImageBatches.removeValue(forKey: chatID)
        guard let handle = activeOperations.removeValue(forKey: chatID) else { return }
        requestStatistics[chatID]?.finish("Stopped")
        if let candidate = regenerationCandidates.removeValue(forKey: chatID) {
            completedImageBytesByMessageID.removeValue(forKey: candidate.originalMessageID)
            completedImageBytesByMessageID.removeValue(forKey: candidate.candidate.id)
            appendRegenerationNotice(
                ErrorNotice(message: "Regeneration stopped; the previous result was kept.", kind: .transport("regeneration-stopped")),
                to: candidate.originalMessageID, in: chatID
            )
        } else if let index = messageIndex(handle.targetMessageID, in: chatID) {
            chats[index.chatIndex].messages[index.messageIndex].state = .stopped
        }
        _ = refreshRetainedPayloadAccounting()
        cancellationPending.insert(chatID)
        engine.cancel(chatID: chatID)
    }

    /// Repeats the latest failed attempt without another user turn; explicit image retries refresh only their seed.
    /// A missing original provider produces a corrective local error rather than rerouting.
    public func retry(chatID: UUID) -> SendResult {
        guard !sessionEnded else { return .localError("This session has ended.") }
        guard let chatIndex = chats.firstIndex(where: { $0.id == chatID }) else {
            return .localError("The chat no longer exists.")
        }
        guard activeOperations[chatID] == nil,
              activeOperations.count < Limits.maxConcurrentOperations else { return .busy }
        guard let failed = chats[chatIndex].messages.last(where: { $0.role == .assistant }),
              Self.isFailed(failed.state), let snapshot = failed.requestSnapshot else {
            return .localError("Retry is available only for a failed assistant request.")
        }
        let settings = settingsProvider()
        switch snapshot.operationKind {
        case .chat:
            guard settings.providers.contains(where: { $0.id == snapshot.providerID && snapshot.matches($0) }) else {
                return .localError("The original provider was removed or edited. Explicitly use current settings for a new request.")
            }
        case .image:
            guard settings.allImageProviders.contains(where: { $0.id == snapshot.providerID }) else {
                return .localError("The original image provider was removed. Explicitly use current settings for a new request.")
            }
        }
        if let template = failed.imageActionTemplate,
           !settings.allImageProviders.contains(where: { $0.id == template.providerID }) {
            return .localError("The original image provider was removed. Start a new request with current settings.")
        }
        let retrySnapshot = snapshot.operationKind == .image ? snapshot.reissuedForImageGeneration() : snapshot
        var assistant = makeAssistantPlaceholder(snapshot: retrySnapshot, imagePrompt: failed.imagePrompt)
        assistant.originatingUserID = failed.originatingUserID
        assistant.referenceNumber = failed.referenceNumber
        assistant.imageActionTemplate = failed.imageActionTemplate
        assistant.imageRepeatPrompt = failed.imageRepeatPrompt
        if let template = failed.imageActionTemplate, let mode = snapshot.providerConfiguration?.imageActionMode {
            pendingImageRequests[chatID] = PendingImageRequest(sourceMessageID: assistant.id, template: template, mode: mode, repeatPrompt: failed.imageRepeatPrompt)
        }
        chats[chatIndex].messages.append(assistant)
        guard startOperation(chatID: chatID, snapshot: retrySnapshot, targetMessageID: assistant.id, kind: retrySnapshot.operationKind) else {
            chats[chatIndex].messages.removeLast()
            pendingImageRequests.removeValue(forKey: chatID)
            _ = refreshRetainedPayloadAccounting()
            return .localError("This retry would exceed the session memory limit. Remove retained content and try again.")
        }
        return .started
    }

    /// Regenerates an explicitly selected or latest terminal result into side storage and replaces it only on success.
    /// Image/chat behavior follows the captured operation kind; the previous result survives candidate failure or Stop.
    public func regenerate(chatID: UUID, messageID: UUID? = nil, useCurrentSettings: Bool = false) -> SendResult {
        guard !sessionEnded else { return .localError("This session has ended.") }
        guard let chatIndex = chats.firstIndex(where: { $0.id == chatID }) else {
            return .localError("The chat no longer exists.")
        }
        guard activeOperations[chatID] == nil,
              activeOperations.count < Limits.maxConcurrentOperations else { return .busy }
        let requestedIndex: Int?
        if let messageID {
            requestedIndex = chats[chatIndex].messages.firstIndex { $0.id == messageID }
        } else {
            requestedIndex = chats[chatIndex].messages.indices.last
        }
        guard let oldIndex = requestedIndex,
              chats[chatIndex].messages[oldIndex].role == .assistant,
              Self.isTerminal(chats[chatIndex].messages[oldIndex].state),
              let oldSnapshot = chats[chatIndex].messages[oldIndex].requestSnapshot else {
            return .localError("Regenerate is available only for a terminal assistant result.")
        }

        let settings = settingsProvider()
        let oldMessage = chats[chatIndex].messages[oldIndex]
        let useOriginal = !useCurrentSettings
        let requestBuildReservation: Reservation?
        if useCurrentSettings {
            do {
                requestBuildReservation = try budget.reserveRequestBuildPeak(vision: oldSnapshot.operationKind == .chat && chats[chatIndex].messages.contains { !$0.isImagePreparation && !$0.photos.isEmpty })
            } catch {
                return .localError("There is not enough session memory to prepare this regeneration. Remove retained content and try again.")
            }
        } else {
            requestBuildReservation = nil
        }
        defer {
            if let requestBuildReservation { budget.releaseRequestBuildPeak(requestBuildReservation) }
        }
        let snapshot: RequestSnapshot
        var currentActionTemplate: RequestSnapshot?
        var currentRepeatPrompt: String?
        do {
            switch oldSnapshot.operationKind {
            case .chat:
                let originalProviderExists = settings.providers.contains(where: { $0.id == oldSnapshot.providerID })
                guard useCurrentSettings || originalProviderExists else {
                    return .localError("The original provider was removed. Explicitly choose current settings to regenerate.")
                }
                let providerID = useOriginal ? oldSnapshot.providerID : chats[chatIndex].providerID
                let modelID = useOriginal ? oldSnapshot.modelID : chats[chatIndex].modelID
                guard let selectedProviderID = providerID,
                      let selectedModelID = modelID,
                      let provider = settings.providers.first(where: { $0.id == selectedProviderID }) else {
                    return .localError("Select an available provider and model before regenerating with current settings.")
                }
                if useOriginal {
                    guard oldSnapshot.matches(provider) else {
                        return .localError("The original provider was edited. Explicitly choose current settings to regenerate.")
                    }
                    snapshot = oldSnapshot.reissued()
                } else {
                    var requestChat = chats[chatIndex]
                    // A historical regeneration sees only its original preceding context, never later turns.
                    requestChat.messages = Array(requestChat.messages.prefix(oldIndex))
                    // Never substitute an older attachment when the originating question was deleted.
                    guard let source = oldMessage.originatingUserID,
                          let userIndex = requestChat.messages.firstIndex(where: { $0.id == source && $0.role == .user }) else {
                        return .localError("The original question is unavailable. Send a new message instead.")
                    }
                    requestChat.messages[userIndex].isImagePreparation = false
                    requestChat.providerID = selectedProviderID
                    requestChat.modelID = selectedModelID
                    (snapshot, currentActionTemplate, currentRepeatPrompt) = try buildChatAction(chat: requestChat, provider: provider, settings: settings)
                }
            case .image:
                guard let prompt = oldMessage.imagePrompt else {
                    return .localError("The original image prompt is unavailable.")
                }
                if useOriginal {
                    guard settings.allImageProviders.contains(where: { $0.id == oldSnapshot.providerID }) else {
                        return .localError("The original image provider was removed. Explicitly choose current settings to regenerate.")
                    }
                    snapshot = oldSnapshot.reissuedForImageGeneration()
                } else {
                    guard let imageProvider = imageProvider(for: chats[chatIndex], settings: settings),
                          ConfigValidator.validateImageProvider(imageProvider).isEmpty else {
                        return .localError("The image provider is not configured or is invalid.")
                    }
                    snapshot = try requestBuilding.buildImageRequest(
                        chatID: chatID, prompt: prompt, size: imageProvider.defaultSize,
                        imageProvider: imageProvider, settings: settings
                    )
                }
            }
        } catch {
            return .localError("The request could not be rebuilt from the current settings.")
        }

        var candidate = makeAssistantPlaceholder(snapshot: snapshot, imagePrompt: oldMessage.imagePrompt)
        // Preserve the prompt display, but never give a replacement its predecessor's score.
        candidate.originatingUserID = oldMessage.originatingUserID
        candidate.referenceNumber = oldMessage.referenceNumber
        // Explicit original-settings replay preserves its captured image destination and action protocol.
        if let template = useCurrentSettings ? currentActionTemplate : oldMessage.imageActionTemplate,
           let mode = snapshot.providerConfiguration?.imageActionMode {
            candidate.imageActionTemplate = template
            candidate.imageRepeatPrompt = useCurrentSettings ? currentRepeatPrompt : oldMessage.imageRepeatPrompt
            pendingImageRequests[chatID] = PendingImageRequest(sourceMessageID: candidate.id, template: template, mode: mode,
                                                              repeatPrompt: candidate.imageRepeatPrompt)
        }
        regenerationCandidates[chatID] = RegenerationCandidate(
            originalMessageID: oldMessage.id,
            candidate: candidate
        )
        guard startOperation(
            chatID: chatID, snapshot: snapshot, targetMessageID: candidate.id, kind: snapshot.operationKind,
            releasingRequestBuildReservation: requestBuildReservation
        ) else {
            regenerationCandidates.removeValue(forKey: chatID)
            pendingImageRequests.removeValue(forKey: chatID)
            _ = refreshRetainedPayloadAccounting()
            return .localError("This regeneration would exceed the session memory limit. Remove retained content and try again.")
        }
        return .started
    }

    /// Repoints chats affected by committed provider deletions; unsupported replacements disconnect cleanly.
    /// Live requests retain their immutable snapshots and are never redirected mid-flight.
    public func applyProviderDeletions(replacedBy: [UUID: UUID], disconnected: Set<UUID>) {
        let settings = settingsProvider()
        for index in chats.indices {
            guard let deletedID = chats[index].providerID,
                  disconnected.contains(deletedID) || replacedBy[deletedID] != nil else { continue }
            if disconnected.contains(deletedID) {
                chats[index].providerID = nil
                chats[index].modelID = nil
                continue
            }
            guard let replacementID = replacedBy[deletedID],
                  let replacement = settings.providers.first(where: { $0.id == replacementID }) else {
                chats[index].providerID = nil
                chats[index].modelID = nil
                continue
            }
            let retainedModel = chats[index].modelID.flatMap { selected in
                replacement.models.contains(where: { $0.id == selected }) ? selected : nil
            }
            let fallback = replacement.models.first?.id
            guard let modelID = retainedModel ?? fallback else {
                chats[index].providerID = nil
                chats[index].modelID = nil
                continue
            }
            chats[index].providerID = replacementID
            chats[index].modelID = modelID
        }
    }

    /// Invalidates every handle and clears session content, regeneration candidates and retained image bytes before termination.
    public func endSession() {
        guard !sessionEnded else { return }
        sessionEnded = true
        let chatIDs = Array(activeOperations.keys)
        activeOperations.removeAll()
        regenerationCandidates.removeAll()
        queuedSubmissions.removeAll()
        cancellationPending.removeAll()
        pendingImageRequests.removeAll()
        pendingImageBatches.removeAll()
        completedImageBytesByMessageID.removeAll()
        activeAttachmentDropTokens.removeAll()
        invalidatedAttachmentDropTokens.removeAll()
        for chatID in chatIDs { engine.cancel(chatID: chatID) }
        chats.removeAll()
        autoNamedChatIDs.removeAll()
        latestAttachmentDropTokens.removeAll()
        selectedChatID = nil
        nextGenerations.removeAll()
        taskStartedUptime.removeAll()
        requestStatistics.removeAll()
        memoryBudgetMessage = nil
        _ = refreshRetainedPayloadAccounting()
    }

    /// Applies first-stream auto-naming and ignores callbacks from replaced, canceled or deleted operations.
    public func didBeginStreaming(handle: OperationHandle) {
        guard isLive(handle), let chatIndex = chats.firstIndex(where: { $0.id == handle.chatID }) else { return }
        requestStatistics[handle.chatID]?.state = handle.kind == .image ? "Generating" : "Receiving"
        guard !chats[chatIndex].manuallyNamed,
              !autoNamedChatIDs.contains(handle.chatID) else { return }
        guard let target = chats[chatIndex].messages.firstIndex(where: { $0.id == handle.targetMessageID }),
              let userMessage = chats[chatIndex].messages.prefix(target).last(where: { $0.role == .user && $0.state != .queued }) else { return }
        let normalized = userMessage.answerText
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        if normalized.isEmpty {
            guard !userMessage.attachments.isEmpty else { return }
            chats[chatIndex].title = "Attachments"
        } else {
            chats[chatIndex].title = Self.generatedTitle(from: normalized)
        }
        autoNamedChatIDs.insert(handle.chatID)
    }

    /// Produces a compact title from the first words, adding an ellipsis when content is omitted.
    private static func generatedTitle(from text: String) -> String {
        let words = text.split(whereSeparator: { $0.isWhitespace })
        let normalized = words.joined(separator: " ")
        guard words.count > maximumAutoTitleWords || normalized.count > maximumAutoTitleCharacters else {
            return normalized
        }

        // Reserve one grapheme for the ellipsis and prefer complete words over a mid-word cut.
        let contentLimit = maximumAutoTitleCharacters - 1
        var titleWords: [Substring] = []
        var titleLength = 0
        for word in words.prefix(maximumAutoTitleWords) {
            let proposedLength = titleLength + (titleWords.isEmpty ? 0 : 1) + word.count
            guard proposedLength <= contentLimit else { break }
            titleWords.append(word)
            titleLength = proposedLength
        }

        let title: String
        if titleWords.isEmpty {
            title = String(words[0].prefix(contentLimit))
        } else {
            title = titleWords.joined(separator: " ")
        }
        return title + "…"
    }

    /// Appends fragments to the active target, coalescing each thought/answer channel across interleaved fragments.
    public func didAppend(handle: OperationHandle, thought: String?, answer: String?) {
        let structured = pendingImageRequests[handle.chatID].map {
            $0.mode == .structured && $0.sourceMessageID == handle.targetMessageID && !(answer?.isEmpty ?? true)
        } ?? false
        let count = (structured ? 0 : (thought?.count ?? 0)) + (answer?.count ?? 0)
        if isLive(handle), count > 0 {
            if requestStatistics[handle.chatID]?.firstOutputUptime == nil {
                requestStatistics[handle.chatID]?.firstOutputUptime = ProcessInfo.processInfo.systemUptime
            }
            requestStatistics[handle.chatID]?.outputCharacters += count
        }
        if isLive(handle), handle.kind == .chat, var batch = pendingImageBatches[handle.chatID],
           var match = batch.match {
            guard let answer, !answer.isEmpty else { return }
            guard match.response.utf8.count + answer.utf8.count <= ImagePromptPlan.maximumAnswerBytes else {
                failForMemoryBudget(handle)
                return
            }
            match.response += answer
            batch.match = match
            pendingImageBatches[handle.chatID] = batch
            guard recordStreamedPayload(thought: nil, answer: answer) else { failForMemoryBudget(handle); return }
            return
        }
        if isLive(handle), var pending = pendingImageRequests[handle.chatID], pending.mode == .structured,
           pending.sourceMessageID == handle.targetMessageID, let answer, !answer.isEmpty {
            let previous = pending.arguments ?? ""
            guard previous.utf8.count + answer.utf8.count <= ImagePromptPlan.maximumAnswerBytes else {
                failForMemoryBudget(handle); return
            }
            pending.arguments = previous + answer
            pendingImageRequests[handle.chatID] = pending
            guard refreshRetainedPayloadAccounting() else { failForMemoryBudget(handle); return }
            if let thought { didAppend(handle: handle, thought: thought, answer: nil) }
            return
        }

        guard isLive(handle) else { return }
        if var candidate = regenerationCandidates[handle.chatID], candidate.candidate.id == handle.targetMessageID {
            let previous = candidate
            if let thought, !thought.isEmpty { Self.append(thought, asThoughtTo: &candidate.candidate.parts) }
            if let answer, !answer.isEmpty { Self.append(answer, asAnswerTo: &candidate.candidate.parts) }
            regenerationCandidates[handle.chatID] = candidate
            if !recordStreamedPayload(thought: thought, answer: answer) {
                regenerationCandidates[handle.chatID] = previous
                failForMemoryBudget(handle)
            }
        } else if let location = messageIndex(handle.targetMessageID, in: handle.chatID) {
            let previous = chats[location.chatIndex].messages[location.messageIndex]
            if let thought, !thought.isEmpty {
                Self.append(thought, asThoughtTo: &chats[location.chatIndex].messages[location.messageIndex].parts)
            }
            if let answer, !answer.isEmpty {
                Self.append(answer, asAnswerTo: &chats[location.chatIndex].messages[location.messageIndex].parts)
            }
            if !recordStreamedPayload(thought: thought, answer: answer) {
                chats[location.chatIndex].messages[location.messageIndex] = previous
                failForMemoryBudget(handle)
            }
        }
    }

    /// Resolves one terminal outcome, removes its live handle, and commits or discards regeneration candidates.
    public func didFinish(handle: OperationHandle, outcome: OperationOutcome) {
        handleTerminal(handle: handle, outcome: outcome, decodedImage: nil)
    }

    /// Commits a coordinator-validated image directly, without repeating image decoding on MainActor.
    public func didFinishDecodedImage(handle: OperationHandle, image: ImagePart, originalBytes: Data) {
        handleTerminal(handle: handle, outcome: .completedImage(originalBytes), decodedImage: image)
    }

    /// Applies one terminal callback only while its handle remains current, preserving stale-result cancellation guards.
    private func handleTerminal(handle: OperationHandle, outcome: OperationOutcome, decodedImage: ImagePart?) {
        guard isLive(handle) else {
            if activeOperations[handle.chatID] == nil {
                cancellationPending.remove(handle.chatID)
                drainQueuedSubmissions()
            }
            return
        }
        defer {
            // Follow-on images start synchronously below. Notify only when the logical
            // submission has no remaining active operation, before admitting queued work.
            if activeOperations[handle.chatID] == nil,
               let started = taskStartedUptime.removeValue(forKey: handle.chatID) {
                let successful: Bool
                switch outcome {
                case .completed, .completedImage: successful = true
                case .stopped, .failed: successful = false
                }
                if successful, requestStatistics[handle.chatID]?.state == "Completed",
                   let location = messageIndex(handle.targetMessageID, in: handle.chatID),
                   chats[location.chatIndex].messages[location.messageIndex].state == .completed,
                   chats[location.chatIndex].messages[location.messageIndex].error == nil {
                    onTaskCompleted?(max(0, taskUptime() - started))
                }
            }
            drainQueuedSubmissions()
        }
        switch outcome {
        case .completed, .completedImage: requestStatistics[handle.chatID]?.finish("Completed")
        case .stopped: requestStatistics[handle.chatID]?.finish("Stopped")
        case .failed: requestStatistics[handle.chatID]?.finish("Failed")
        }
        activeOperations.removeValue(forKey: handle.chatID)
        let pendingImage = pendingImageRequests.removeValue(forKey: handle.chatID)
        let pendingBatch = pendingImageBatches.removeValue(forKey: handle.chatID)
        if let candidate = regenerationCandidates.removeValue(forKey: handle.chatID),
           candidate.candidate.id == handle.targetMessageID {
            let original = messageIndex(candidate.originalMessageID, in: handle.chatID)
                .map { chats[$0.chatIndex].messages[$0.messageIndex] }
            resolveRegeneration(candidate, outcome: outcome, decodedImage: decodedImage, chatID: handle.chatID)
            if !refreshRetainedPayloadAccounting(), let original,
               let location = messageIndex(candidate.originalMessageID, in: handle.chatID) {
                chats[location.chatIndex].messages[location.messageIndex] = original
                appendRegenerationNotice(memoryBudgetNotice, to: candidate.originalMessageID, in: handle.chatID)
                _ = refreshRetainedPayloadAccounting()
            }
            if let pendingImage, case .completed = outcome,
               let replacement = messageIndex(candidate.candidate.id, in: handle.chatID) {
                finishPromptThenImage(pendingImage, handle: handle, outcome: outcome,
                    answer: chats[replacement.chatIndex].messages[replacement.messageIndex].answerText)
            }
            return
        }
        guard let location = messageIndex(handle.targetMessageID, in: handle.chatID) else {
            completedImageBytesByMessageID.removeValue(forKey: handle.targetMessageID)
            return
        }
        var message = chats[location.chatIndex].messages[location.messageIndex]
        apply(outcome, decodedImage: decodedImage, to: &message)
        chats[location.chatIndex].messages[location.messageIndex] = message
        if !refreshRetainedPayloadAccounting(), case .completedImage = outcome {
            var failedMessage = chats[location.chatIndex].messages[location.messageIndex]
            failedMessage.parts.removeAll { if case .image = $0 { true } else { false } }
            failedMessage.state = .failed
            failedMessage.parts.append(.error(memoryBudgetNotice))
            chats[location.chatIndex].messages[location.messageIndex] = failedMessage
            _ = refreshRetainedPayloadAccounting()
        }
        if let pendingBatch, let match = pendingBatch.match, pendingBatch.targetMessageID == handle.targetMessageID {
            if chats[location.chatIndex].messages[location.messageIndex].state == .completed, message.error == nil {
                advanceReference(pendingBatch, match: match, handle: handle)
            } else if handle.kind == .chat {
                chats[location.chatIndex].messages[location.messageIndex].parts.removeAll { if case .answer = $0 { return true }; return false }
                _ = refreshRetainedPayloadAccounting()
            }
        } else if let pendingImage, pendingImage.sourceMessageID == handle.targetMessageID {
            finishPromptThenImage(pendingImage, handle: handle, outcome: outcome, answer: message.answerText)
        } else if let pendingBatch, pendingBatch.targetMessageID == handle.targetMessageID,
                  case .completedImage = outcome,
                  chats[location.chatIndex].messages[location.messageIndex].state == .completed {
            continueImageBatch(pendingBatch, chatID: handle.chatID)
        }
    }

    /// Starts only a validated completed decision; plain native replies remain ordinary conversation.
    private func finishPromptThenImage(_ pending: PendingImageRequest, handle: OperationHandle,
                                       outcome: OperationOutcome, answer: String) {
        guard case .completed(let reason) = outcome else { return }
        if pending.mode == .nativeTools && reason != "tool_calls" { return }
        guard reason == "stop" || reason == "tool_calls" else { return }
        do {
            // Reserve the bounded JSON materialization peak before decoding the untrusted model plan.
            let reservation = try budget.reserveRequestBuildPeak()
            defer { budget.releaseRequestBuildPeak(reservation) }
            let requestedSize = ImageActionPlan.explicitlyRequestedResolution(
                in: latestUserRequestText(in: handle.snapshot)
            )
            var plan = try ImageActionPlan.parse(pending.arguments ?? answer, nativeTool: pending.mode == .nativeTools, maximumCount: pending.template.imageBatchLimit)
                .applyingUserRequestedResolution(requestedSize)
            if case .repeatPrevious(let count, let size) = plan {
                guard let prompt = pending.repeatPrompt else {
                    appendRegenerationNotice(ErrorNotice(message: "Generate an image in this chat first, then ask for another one.",
                        kind: .transport("missing-repeat-image")), to: pending.sourceMessageID, in: handle.chatID)
                    _ = refreshRetainedPayloadAccounting()
                    return
                }
                plan = .images(Array(repeating: prompt, count: count), size: size, reply: "")
            }
            guard let location = messageIndex(pending.sourceMessageID, in: handle.chatID) else { return }
            switch plan {
            case .repeatPrevious: break // Resolved from the captured exact prompt above, never from model-rewritten text.
            case .reply(let reply):
                chats[location.chatIndex].messages[location.messageIndex].parts.removeAll {
                    if case .answer = $0 { return true }; return false
                }
                chats[location.chatIndex].messages[location.messageIndex].parts.append(.answer(reply))
                _ = refreshRetainedPayloadAccounting()
            case .images(let prompts, let size, let reply):
                // Planning JSON and earlier image commands must never masquerade as the story on a later turn.
                chats[location.chatIndex].messages[location.messageIndex].isImagePreparation = true
                if let userIndex = chats[location.chatIndex].messages[..<location.messageIndex].lastIndex(where: { $0.role == .user && $0.imagePrompt == nil }) {
                    chats[location.chatIndex].messages[userIndex].isImagePreparation = true
                }
                if !reply.isEmpty { chats[location.chatIndex].messages[location.messageIndex].parts.append(.answer(reply)) }
                guard refreshRetainedPayloadAccounting() else { throw BudgetError.overReservation }
                guard let sizedTemplate = pending.template.withImageResolution(size) else {
                    throw ImageActionPlanError.invalidPlan
                }
                let snapshot = sizedTemplate.withImagePrompt(prompts[0])
                guard try RequestBuilder().encode(snapshot.body).count <= Limits.requestBodyMaxBytes else {
                    throw RequestBuildError.invalidSettings
                }
                let result = admitImage(chatID: handle.chatID, snapshot: snapshot, prompt: prompts[0], preserveDraft: true,
                    reservation: reservation, remainingPrompts: Array(prompts.dropFirst()))
                guard result == .started else { throw BudgetError.overReservation }
            }
        } catch {
            if error is ImageActionPlanError, !pending.repaired, repairImageAction(pending, handle: handle) { return }
            let message = error is ImageActionPlanError ? ImageActionPlanError.invalidPlan.localizedDescription :
                "The image action could not start within the session limits. No remaining images were started."
            appendRegenerationNotice(ErrorNotice(message: message, kind: .transport("image-action-plan")),
                                     to: pending.sourceMessageID, in: handle.chatID)
            _ = refreshRetainedPayloadAccounting()
        }
    }

    /// Reads text from only the latest user turn in a captured chat request, skipping image payloads and history.
    private func latestUserRequestText(in snapshot: RequestSnapshot) -> String? {
        guard case .array(let messages) = snapshot.body["messages"] else { return nil }
        for message in messages.reversed() {
            guard case .object(let fields) = message,
                  fields["role"] == .string("user"),
                  let content = fields["content"] else { continue }
            if case .string(let text) = content { return text }
            if case .array(let parts) = content {
                let textParts = parts.compactMap { part -> String? in
                    guard case .object(let fields) = part,
                          fields["type"] == .string("text"),
                          case .string(let text)? = fields["text"] else { return nil }
                    return text
                }
                return textParts.isEmpty ? nil : textParts.joined(separator: "\n")
            }
            return nil
        }
        return nil
    }

    /// Makes one schema-repair attempt with captured context/settings, never retries an executed image or a transport failure.
    private func repairImageAction(_ pending: PendingImageRequest, handle: OperationHandle) -> Bool {
        guard let location = messageIndex(pending.sourceMessageID, in: handle.chatID),
              case .array(var messages) = handle.snapshot.body["messages"] else { return false }
        messages.append(.object(["role": .string("user"), "content": .string(
            "The action response did not match the required JSON schema. Return a complete valid action for the preceding user request; mode must be same_scene, different_scenes or repeat_previous; repeat_previous uses images:[] and count1to\(handle.snapshot.imageBatchLimit); images must contain 1 to \(handle.snapshot.imageBatchLimit) objects with a nonempty prompt string. The same_scene prompts must all be identical, and different_scenes prompts must all differ. Include size as WIDTHxHEIGHT only when the user explicitly named both dimensions, preserving them exactly; omit size otherwise. A text reply uses the reply action envelope in structured mode.")]))
        var body = handle.snapshot.body
        body["messages"] = .array(messages)
        if pending.mode == .nativeTools {
            body["tool_choice"] = .object(["type": .string("function"), "function": .object(["name": .string("generate_images")])])
        }
        let snapshot = handle.snapshot.withActionBody(body, reissue: true)
        guard let bytes = try? RequestBuilder().encode(body), bytes.count <= Limits.requestBodyMaxBytes else { return false }
        var repaired = pending
        repaired.arguments = nil
        repaired.repaired = true
        pendingImageRequests[handle.chatID] = repaired
        chats[location.chatIndex].messages[location.messageIndex].requestSnapshot = snapshot
        chats[location.chatIndex].messages[location.messageIndex].state = .sending
        if startOperation(chatID: handle.chatID, snapshot: snapshot, targetMessageID: pending.sourceMessageID, kind: .chat) { return true }
        pendingImageRequests.removeValue(forKey: handle.chatID)
        chats[location.chatIndex].messages[location.messageIndex].state = .completed
        return false
    }

    /// Retains validated transport arguments only for the matching live image decision, within the shared RAM ledger.
    public func didReceiveImageToolCall(handle: OperationHandle, arguments: String) {
        guard isLive(handle), var pending = pendingImageRequests[handle.chatID], pending.mode == .nativeTools,
              pending.sourceMessageID == handle.targetMessageID else { return }
        pending.arguments = arguments
        pendingImageRequests[handle.chatID] = pending
        if !refreshRetainedPayloadAccounting() { failForMemoryBudget(handle) }
    }

    /// Reuses the captured endpoint for the next ordinary batch prompt.
    private func continueImageBatch(_ pending: PendingImageBatch, chatID: UUID) {
        guard let prompt = pending.prompts.first else { return }
        let previousPrompt = pending.template.body["prompt"]
        do {
            let reservation = try budget.reserveRequestBuildPeak()
            defer { budget.releaseRequestBuildPeak(reservation) }
            let result = admitImage(chatID: chatID, snapshot: pending.template.withImagePrompt(prompt),
                prompt: prompt, preserveDraft: true, reservation: reservation,
                remainingPrompts: Array(pending.prompts.dropFirst()), includePromptTurn: previousPrompt != .string(prompt),
                batchStartedUptime: pending.startedUptime)
            if result != .started { throw RequestBuildError.invalidSettings }
        } catch {
            appendRegenerationNotice(ErrorNotice(message: "The remaining images could not start within the session limits. Completed images were kept.",
                kind: .transport("image-batch-admission")), to: pending.targetMessageID, in: chatID)
            _ = refreshRetainedPayloadAccounting()
        }
    }

    /// Creates an empty assistant message associated with an immutable request snapshot and optional image prompt.
    private func makeAssistantPlaceholder(snapshot: RequestSnapshot, imagePrompt: String? = nil, id: UUID = UUID()) -> Message {
        Message(
            id: id, role: .assistant, parts: [], state: .sending,
            imagePrompt: imagePrompt, requestSnapshot: snapshot, attachments: []
        )
    }

    /// Registers a live handle only when its retained snapshot copy fits, releases build memory, then starts the engine.
    private func startOperation(
        chatID: UUID,
        snapshot: RequestSnapshot,
        targetMessageID: UUID,
        kind: OperationKind,
        releasingRequestBuildReservation: Reservation? = nil
    ) -> Bool {
        let generation = allocateGeneration(for: chatID)
        let handle = OperationHandle(
            opToken: snapshot.opToken, generation: generation, chatID: chatID,
            kind: kind, snapshotID: snapshot.id, targetMessageID: targetMessageID, snapshot: snapshot
        )
        activeOperations[chatID] = handle
        guard refreshRetainedPayloadAccounting() else {
            activeOperations.removeValue(forKey: chatID)
            return false
        }
        // Measure the encoded request while its build-peak reservation still covers temporary serialization.
        requestStatistics[chatID] = RequestStatistics(snapshot: snapshot)
        if let releasingRequestBuildReservation {
            budget.releaseRequestBuildPeak(releasingRequestBuildReservation)
        }
        if taskStartedUptime[chatID] == nil {
            taskStartedUptime[chatID] = taskUptime()
        }
        engine.start(handle: handle, observer: self)
        return true
    }

    /// Replaces the ledger's retained estimate after a store mutation; failure leaves its prior total intact.
    private func refreshRetainedPayloadAccounting() -> Bool {
        guard let bytes = retainedPayloadEstimate() else { return false }
        guard budget.replaceRetainedPayloadBytes(bytes) else { return false }
        retainedPayloadEstimateBytes = bytes
        return true
    }

    /// Counts retained text, attachment bytes, image bytes and every stored/active request snapshot with overflow checks.
    /// Snapshots are counted per owner even where Swift copy-on-write may share backing storage, giving a conservative bound.
    private func retainedPayloadEstimate() -> Int64? {
        var total: Int64 = 0
        for chat in chats {
            guard Self.add(chat.draft, to: &total) else { return nil }
            for message in chat.messages {
                for part in message.parts {
                    switch part {
                    case .thought(let text), .answer(let text):
                        guard Self.add(text, to: &total) else { return nil }
                    case .image(let image):
                        guard Self.add(image, to: &total) else { return nil }
                    case .error:
                        // Sanitized notices are bounded metadata, not retained conversation payload.
                        break
                    }
                }
                for attachment in message.attachments {
                    guard Self.add(attachment, to: &total) else { return nil }
                }
                if let snapshot = message.requestSnapshot,
                   !Self.add(snapshot, to: &total) { return nil }
                if let template = message.imageActionTemplate,
                   !Self.add(template, to: &total) { return nil }
                if let prompt = message.imageRepeatPrompt, !Self.add(prompt, to: &total) { return nil }
            }
        }
        for submission in queuedSubmissions {
            guard Self.add(submission.draft, to: &total), Self.add(submission.settingsBytes, to: &total) else { return nil }
            if let system = submission.systemOverride, !Self.add(system, to: &total) { return nil }
        }
        for pending in pendingImageRequests.values {
            guard Self.add(pending.template, to: &total) else { return nil }
            if let arguments = pending.arguments, !Self.add(arguments, to: &total) { return nil }
            if let prompt = pending.repeatPrompt, !Self.add(prompt, to: &total) { return nil }
        }
        for pending in pendingImageBatches.values {
            guard Self.add(pending.template, to: &total) else { return nil }
            if let match = pending.match {
                guard Self.add(match.prompt, to: &total), Self.add(match.bestPrompt, to: &total),
                      Self.add(match.source, to: &total), Self.add(match.instructions, to: &total),
                      Self.add(match.response, to: &total), Self.add(match.provider, to: &total),
                      Self.add(match.globalPrompt, to: &total), Self.add(match.model, to: &total),
                      Self.add(Int64(match.ranking.count * 16), to: &total) else { return nil }
            }
            for prompt in pending.prompts where !Self.add(prompt, to: &total) { return nil }
        }
        for handle in activeOperations.values {
            guard Self.add(handle.snapshot, to: &total) else { return nil }
        }
        for candidate in regenerationCandidates.values {
            if let prompt = candidate.candidate.imageRepeatPrompt, !Self.add(prompt, to: &total) { return nil }
            if let template = candidate.candidate.imageActionTemplate, !Self.add(template, to: &total) { return nil }
            for part in candidate.candidate.parts {
                switch part {
                case .thought(let text), .answer(let text):
                    guard Self.add(text, to: &total) else { return nil }
                case .image(let image):
                    guard Self.add(image, to: &total) else { return nil }
                case .error:
                    break
                }
            }
            if let snapshot = candidate.candidate.requestSnapshot,
               !Self.add(snapshot, to: &total) { return nil }
        }
        return total
    }

    /// Adds one nonnegative byte amount without allowing integer overflow.
    private static func add(_ bytes: Int64, to total: inout Int64) -> Bool {
        guard bytes >= 0 else { return false }
        let (next, overflow) = total.addingReportingOverflow(bytes)
        guard !overflow else { return false }
        total = next
        return true
    }

    /// Adds a string's UTF-8 payload length to a retained estimate.
    private static func add(_ value: String, to total: inout Int64) -> Bool {
        guard let bytes = Int64(exactly: value.utf8.count) else { return false }
        return add(bytes, to: &total)
    }

    /// Counts saveable image bytes and the decoded RGBA pixel allocation retained for display.
    private static func add(_ image: ImagePart, to total: inout Int64) -> Bool {
        guard let width = Int64(exactly: image.pixelWidth), width > 0,
              let height = Int64(exactly: image.pixelHeight), height > 0,
              let dataBytes = Int64(exactly: image.data.count) else { return false }
        let (pixelCount, pixelOverflow) = width.multipliedReportingOverflow(by: height)
        let (pixelBytes, byteOverflow) = pixelCount.multipliedReportingOverflow(by: 4)
        guard !pixelOverflow, !byteOverflow,
              add(dataBytes, to: &total), add(pixelBytes, to: &total) else { return false }
        return true
    }

    /// Adds an attachment's actual retained representation rather than its original source-file size.
    private static func add(_ attachment: Attachment, to total: inout Int64) -> Bool {
        guard add(attachment.fileName, to: &total) else { return false }
        switch attachment.kind {
        case .image(_, let data, _):
            return add(Int64(data.count), to: &total)
        case .text(_, let text, _):
            return add(text, to: &total)
        case .binary(_, let base64):
            return add(base64, to: &total)
        case .note(_, _):
            // Oversized binary notes retain only the metadata number, never the source file contents.
            return add(8, to: &total)
        }
    }

    /// Counts the visible draft text and transformed attachment representations retained by one composer.
    private static func add(_ draft: ComposerState, to total: inout Int64) -> Bool {
        guard add(draft.text, to: &total) else { return false }
        for attachment in draft.attachments {
            guard add(attachment, to: &total) else { return false }
        }
        return true
    }

    /// Returns one draft's conservative payload estimate without rescanning conversation history.
    private static func payloadBytes(in draft: ComposerState) -> Int64? {
        var total: Int64 = 0
        return add(draft, to: &total) ? total : nil
    }

    /// Atomically charges newly streamed text against the active peak and updates the local retained estimate.
    private func recordStreamedPayload(thought: String?, answer: String?) -> Bool {
        var delta: Int64 = 0
        for text in [thought, answer].compactMap({ $0 }) {
            guard let byteCount = Int64(exactly: text.utf8.count) else { return false }
            let (next, overflow) = delta.addingReportingOverflow(byteCount)
            guard !overflow else { return false }
            delta = next
        }
        let (nextEstimate, estimateOverflow) = retainedPayloadEstimateBytes.addingReportingOverflow(delta)
        guard !estimateOverflow else { return false }
        if delta > 0, !budget.adjustRetainedPayloadBytes(by: delta) { return false }
        retainedPayloadEstimateBytes = nextEstimate
        return true
    }

    /// Counts a captured request body and its transport headers; each owning snapshot is measured separately.
    private static func add(_ snapshot: RequestSnapshot, to total: inout Int64) -> Bool {
        guard add(snapshot.baseURL.absoluteString, to: &total),
              add(snapshot.operationPath, to: &total),
              add(snapshot.modelID, to: &total) else { return false }
        for (key, value) in snapshot.headers {
            guard add(key, to: &total), add(value, to: &total) else { return false }
        }
        for (key, value) in snapshot.body {
            guard add(key, to: &total), add(value, to: &total) else { return false }
        }
        if let configuration = snapshot.providerConfiguration,
           !add(configuration, to: &total) { return false }
        return true
    }

    /// Counts strings retained in a replayable provider configuration captured with the snapshot.
    private static func add(_ configuration: ProviderConfig, to total: inout Int64) -> Bool {
        guard add(configuration.name, to: &total),
              add(configuration.baseURL, to: &total),
              add(configuration.paths.chat, to: &total),
              add(configuration.paths.images, to: &total),
              add(configuration.paths.models, to: &total),
              add(configuration.modelListPath, to: &total),
              add(configuration.auth.headerName, to: &total),
              add(configuration.auth.secret, to: &total),
              add(configuration.systemPrompt, to: &total),
              add(configuration.parameters.extraJSON, to: &total) else { return false }
        for header in configuration.customHeaders {
            guard add(header.name, to: &total), add(header.value, to: &total) else { return false }
        }
        for model in configuration.models {
            guard add(model.id, to: &total), add(model.name, to: &total) else { return false }
        }
        if let selectedModelID = configuration.selectedModelID,
           !add(selectedModelID, to: &total) { return false }
        for (modelID, override) in configuration.modelOverrides {
            guard add(modelID, to: &total), add(override.extraJSON, to: &total) else { return false }
            for value in override.stop ?? [] where !add(value, to: &total) { return false }
            for value in override.omittedParameterNames ?? [] where !add(value, to: &total) { return false }
            if let profile = override.thoughtProfile,
               !add(profile, to: &total) { return false }
        }
        for value in configuration.parameters.stop where !add(value, to: &total) { return false }
        return add(configuration.thoughtProfile, to: &total)
    }

    /// Counts configured thought field paths and marker delimiters retained in a request snapshot.
    private static func add(_ profile: ThoughtProfile, to total: inout Int64) -> Bool {
        for path in profile.nativeFieldPaths where !add(path, to: &total) { return false }
        for pair in profile.markerPairs {
            guard add(pair.open, to: &total), add(pair.close, to: &total) else { return false }
        }
        return true
    }

    /// Counts nested JSON values without serializing or allocating a second encoded request body.
    private static func add(_ value: JSONValue, to total: inout Int64) -> Bool {
        switch value {
        case .string(let string):
            return add(string, to: &total)
        case .number:
            return add(8, to: &total)
        case .bool, .null:
            return add(1, to: &total)
        case .array(let values):
            for value in values where !add(value, to: &total) { return false }
            return true
        case .object(let values):
            for (key, value) in values {
                guard add(key, to: &total), add(value, to: &total) else { return false }
            }
            return true
        }
    }

    /// Marks the current target failed and cancels its transport when a streamed fragment cannot be retained.
    private func failForMemoryBudget(_ handle: OperationHandle) {
        taskStartedUptime.removeValue(forKey: handle.chatID)
        guard let current = activeOperations[handle.chatID],
              current.opToken == handle.opToken,
              current.generation == handle.generation else { return }
        requestStatistics[handle.chatID]?.finish("Failed")
        activeOperations.removeValue(forKey: handle.chatID)
        pendingImageRequests.removeValue(forKey: handle.chatID)
        pendingImageBatches.removeValue(forKey: handle.chatID)
        if let candidate = regenerationCandidates.removeValue(forKey: handle.chatID) {
            completedImageBytesByMessageID.removeValue(forKey: candidate.originalMessageID)
            completedImageBytesByMessageID.removeValue(forKey: candidate.candidate.id)
            appendRegenerationNotice(memoryBudgetNotice, to: candidate.originalMessageID, in: handle.chatID)
        } else if let location = messageIndex(handle.targetMessageID, in: handle.chatID) {
            chats[location.chatIndex].messages[location.messageIndex].state = .failed
            chats[location.chatIndex].messages[location.messageIndex].parts.append(.error(memoryBudgetNotice))
        }
        _ = refreshRetainedPayloadAccounting()
        cancellationPending.insert(handle.chatID)
        engine.cancel(chatID: handle.chatID)
    }

    /// A stable, content-free notice used when retained payload reaches the shared session cap.
    private var memoryBudgetNotice: ErrorNotice {
        ErrorNotice(
            message: "The session memory limit was reached. This partial result was kept; remove retained content before trying again.",
            kind: .transport("memory-budget-exceeded")
        )
    }

    /// Returns the current generation and advances the per-chat counter without wrapping.
    private func allocateGeneration(for chatID: UUID) -> UInt64 {
        let generation = nextGenerations[chatID] ?? 0
        let (next, overflow) = generation.addingReportingOverflow(1)
        precondition(!overflow, "Per-chat operation generation exhausted")
        nextGenerations[chatID] = next
        return generation
    }

    /// Removes a handle before cancellation so any immediate engine callback is stale by construction.
    private func invalidateAndCancelOperation(for chatID: UUID) {
        taskStartedUptime.removeValue(forKey: chatID)
        pendingImageRequests.removeValue(forKey: chatID)
        pendingImageBatches.removeValue(forKey: chatID)
        guard activeOperations.removeValue(forKey: chatID) != nil else { return }
        requestStatistics[chatID]?.finish("Stopped")
        regenerationCandidates.removeValue(forKey: chatID)
        cancellationPending.insert(chatID)
        engine.cancel(chatID: chatID)
    }

    /// Confirms that all three operation identity fields still name the live chat operation.
    private func isLive(_ handle: OperationHandle) -> Bool {
        guard !sessionEnded,
              chats.contains(where: { $0.id == handle.chatID }),
              let current = activeOperations[handle.chatID] else { return false }
        return current.chatID == handle.chatID && current.opToken == handle.opToken && current.generation == handle.generation
    }

    /// Finds a visible message and its containing chat without retaining array indices across mutations.
    private func messageIndex(_ messageID: UUID, in chatID: UUID) -> (chatIndex: Int, messageIndex: Int)? {
        guard let chatIndex = chats.firstIndex(where: { $0.id == chatID }),
              let messageIndex = chats[chatIndex].messages.firstIndex(where: { $0.id == messageID }) else { return nil }
        return (chatIndex, messageIndex)
    }

    /// Appends a coordinator-validated image directly or decodes raw compatibility payloads from scripted engines.
    private func apply(_ outcome: OperationOutcome, decodedImage: ImagePart?, to message: inout Message) {
        // Terminal handling removes any stale slot first; a completed image adds and consumes only its own bytes below.
        completedImageBytesByMessageID.removeValue(forKey: message.id)
        switch outcome {
        case .completed(let reason):
            message.state = .completed
            if reason == "length" {
                message.parts.append(.error(ErrorNotice(
                    message: "The generation token limit was reached. Your partial answer is kept. Increase Generation token limit in Settings → Providers for longer stories.",
                    kind: .transport("output-truncated")
                )))
            } else if reason == "content_filter" {
                message.parts.append(.error(ErrorNotice(
                    message: "The provider filtered part of this response.",
                    kind: .transport("content-filtered")
                )))
            }
        case .completedImage(let bytes):
            if let decodedImage {
                message.parts.append(.image(decodedImage))
                message.state = .completed
                return
            }
            // Store ownership is keyed by the validated target ID, then removed before decoding so raw bytes are never replayed.
            completedImageBytesByMessageID[message.id] = bytes
            guard let ownedBytes = completedImageBytesByMessageID.removeValue(forKey: message.id) else {
                message.state = .failed
                message.parts.append(.error(ErrorNotice(message: ImageDecodeError.decodeFailed.localizedDescription, kind: .transport("image-decode"))))
                return
            }
            do {
                let decoded = try ImageDecoding.decode(ownedBytes)
                message.parts.append(.image(ImagePart(
                    data: decoded.data, mimeType: decoded.mimeType, fileExtension: decoded.fileExtension,
                    pixelWidth: decoded.pixelWidth, pixelHeight: decoded.pixelHeight
                )))
                message.state = .completed
            } catch let error as ImageDecodeError {
                message.state = .failed
                message.parts.append(.error(ErrorNotice(message: error.localizedDescription, kind: .transport("image-decode"))))
            } catch {
                message.state = .failed
                message.parts.append(.error(ErrorNotice(message: ImageDecodeError.decodeFailed.localizedDescription, kind: .transport("image-decode"))))
            }
        case .stopped:
            message.state = .stopped
        case .failed(let notice):
            message.state = .failed
            message.parts.append(.error(notice))
        }
    }

    /// Atomically swaps a successful candidate or retains the old result with a failed-attempt notice.
    /// Scripted raw image outcomes use the identity table; real coordinator results arrive predecoded.
    private func resolveRegeneration(
        _ candidate: RegenerationCandidate,
        outcome: OperationOutcome,
        decodedImage: ImagePart?,
        chatID: UUID
    ) {
        guard let location = messageIndex(candidate.originalMessageID, in: chatID) else {
            completedImageBytesByMessageID.removeValue(forKey: candidate.originalMessageID)
            completedImageBytesByMessageID.removeValue(forKey: candidate.candidate.id)
            return
        }
        switch outcome {
        case .completed(let reason):
            var replacement = candidate.candidate
            replacement.state = .completed
            if reason == "length" {
                replacement.parts.append(.error(ErrorNotice(
                    message: "The generation token limit was reached. Your partial answer is kept. Increase Generation token limit in Settings → Providers for longer stories.",
                    kind: .transport("output-truncated")
                )))
            } else if reason == "content_filter" {
                replacement.parts.append(.error(ErrorNotice(
                    message: "The provider filtered part of this response.",
                    kind: .transport("content-filtered")
                )))
            }
            completedImageBytesByMessageID.removeValue(forKey: candidate.originalMessageID)
            completedImageBytesByMessageID.removeValue(forKey: candidate.candidate.id)
            chats[location.chatIndex].messages[location.messageIndex] = replacement
        case .completedImage(let bytes):
            if let decodedImage {
                var replacement = candidate.candidate
                replacement.parts.append(.image(decodedImage))
                replacement.state = .completed
                chats[location.chatIndex].messages[location.messageIndex] = replacement
                return
            }
            completedImageBytesByMessageID[candidate.originalMessageID] = bytes
            guard let ownedBytes = completedImageBytesByMessageID.removeValue(forKey: candidate.originalMessageID) else {
                appendRegenerationNotice(imageDecodeFailureNotice, to: candidate.originalMessageID, in: chatID)
                return
            }
            completedImageBytesByMessageID[candidate.candidate.id] = ownedBytes
            guard let candidateBytes = completedImageBytesByMessageID.removeValue(forKey: candidate.candidate.id) else {
                appendRegenerationNotice(imageDecodeFailureNotice, to: candidate.originalMessageID, in: chatID)
                return
            }
            do {
                let decoded = try ImageDecoding.decode(candidateBytes)
                var replacement = candidate.candidate
                replacement.parts.append(.image(ImagePart(
                    data: decoded.data, mimeType: decoded.mimeType, fileExtension: decoded.fileExtension,
                    pixelWidth: decoded.pixelWidth, pixelHeight: decoded.pixelHeight
                )))
                replacement.state = .completed
                chats[location.chatIndex].messages[location.messageIndex] = replacement
            } catch let error as ImageDecodeError {
                appendRegenerationNotice(ErrorNotice(message: error.localizedDescription, kind: .transport("image-decode")), to: candidate.originalMessageID, in: chatID)
            } catch {
                appendRegenerationNotice(imageDecodeFailureNotice, to: candidate.originalMessageID, in: chatID)
            }
        case .stopped:
            completedImageBytesByMessageID.removeValue(forKey: candidate.originalMessageID)
            completedImageBytesByMessageID.removeValue(forKey: candidate.candidate.id)
            appendRegenerationNotice(
                ErrorNotice(message: "Regeneration stopped; the previous result was kept.", kind: .transport("regeneration-stopped")),
                to: candidate.originalMessageID, in: chatID
            )
        case .failed(let notice):
            completedImageBytesByMessageID.removeValue(forKey: candidate.originalMessageID)
            completedImageBytesByMessageID.removeValue(forKey: candidate.candidate.id)
            appendRegenerationNotice(notice, to: candidate.originalMessageID, in: chatID)
        }
    }

    /// Creates a generic decode notice without exposing image bytes or decoder internals.
    private var imageDecodeFailureNotice: ErrorNotice {
        ErrorNotice(message: ImageDecodeError.decodeFailed.localizedDescription, kind: .transport("image-decode"))
    }

    /// Adds a regeneration failure/Stop notice to the preserved old assistant result.
    private func appendRegenerationNotice(_ notice: ErrorNotice, to messageID: UUID, in chatID: UUID) {
        guard let location = messageIndex(messageID, in: chatID) else { return }
        chats[location.chatIndex].messages[location.messageIndex].parts.append(.error(notice))
    }

    /// Coalesces every streamed thought fragment into the one thought part, even when answer fragments interleave.
    private static func append(_ text: String, asThoughtTo parts: inout [MessagePart]) {
        if let index = parts.lastIndex(where: { if case .thought = $0 { true } else { false } }),
           case .thought(let previous) = parts[index] {
            parts[index] = .thought(previous + text)
        } else {
            parts.append(.thought(text))
        }
    }

    /// Coalesces every streamed answer fragment into the one answer part, even when thought fragments interleave.
    private static func append(_ text: String, asAnswerTo parts: inout [MessagePart]) {
        if let index = parts.lastIndex(where: { if case .answer = $0 { true } else { false } }),
           case .answer(let previous) = parts[index] {
            parts[index] = .answer(previous + text)
        } else {
            parts.append(.answer(text))
        }
    }

    /// Identifies the request-failed state without imposing equality on the message-state model.
    private static func isFailed(_ state: MessageState) -> Bool {
        if case .failed = state { true } else { false }
    }

    /// Identifies terminal message states; `.sending` is the only nonterminal value.
    private static func isTerminal(_ state: MessageState) -> Bool {
        switch state {
        case .completed, .stopped, .failed: true
        case .sending, .queued: false
        }
    }

    /// Parses positive decimal titles without converting user-provided names to a bounded integer.
    private static func chatNumber(in title: String) -> String? {
        guard title.hasPrefix("Chat ") else { return nil }
        let digits = title.dropFirst(5)
        guard !digits.isEmpty, digits.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        let normalized = String(digits.drop(while: { $0 == "0" }))
        return normalized.isEmpty ? nil : normalized
    }

    /// Compares canonical decimal strings without integer overflow.
    private static func numberLess(_ lhs: String, _ rhs: String) -> Bool {
        lhs.count == rhs.count ? lhs < rhs : lhs.count < rhs.count
    }

    /// Increments a decimal counter; even a manually named Chat Int.max cannot crash creation.
    private static func incrementNumber(_ value: String) -> String {
        var digits = Array(value.utf8)
        for index in digits.indices.reversed() {
            if digits[index] < 57 { digits[index] += 1; return String(decoding: digits, as: UTF8.self) }
            digits[index] = 48
        }
        return "1" + String(decoding: digits, as: UTF8.self)
    }

}

/// A regeneration candidate is isolated from visible history until the attempt succeeds.
private struct RegenerationCandidate {
    let originalMessageID: UUID
    var candidate: Message
}

/// One explicitly requested image step, bound to its prompt-producing turn and captured destination.
private struct PendingImageRequest {
    let sourceMessageID: UUID
    let template: RequestSnapshot
    let mode: ImageActionMode
    var repeatPrompt: String? = nil
    var arguments: String? = nil
    var repaired: Bool = false
}

/// Captures the remaining bounded image count without retaining a separate copy of the prompt text.
private struct PendingImageBatch {
    let targetMessageID: UUID
    let template: RequestSnapshot
    let prompts: [String]
    /// Original planner/batch start retained even when each image has a different prompt turn.
    let startedUptime: TimeInterval
    var match: ReferenceMatch? = nil
}

/// One user-owned FIFO submission with immutable destination settings and execution-time conversation context.
private struct QueuedSubmission {
    /// Monotonic Send time, preserved when execution context is rebuilt after waiting.
    let submittedUptime = ProcessInfo.processInfo.systemUptime
    let chatID: UUID
    let messageID: UUID
    let draft: ComposerState
    let settings: AppSettings
    let settingsBytes: Int64
    let providerID: UUID?
    let modelID: String?
    let imageProviderID: UUID?
    let systemOverride: String?
    let directImagePrompt: String?
    let size: String?
    /// Reserved reply identity; nil only for image-only queue items.
    let assistantMessageID: UUID?
    /// True for an independent voice transcript that must never replace the live composer.
    let preserveComposer: Bool
    /// False for recognized speech so slash-command text remains ordinary conversation text.
    let allowsImageCommand: Bool
}
