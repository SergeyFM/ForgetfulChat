// App.swift — native SwiftUI application shell and composition root.
// This module connects the RAM-only chat stores to the settings-only repository,
// presents welcome/chat/settings views, and ends the session at process exit.
import AppKit
import Combine
import Darwin
import Dispatch
import ForgetfulChat
import SwiftUI

/// Navigation destinations shared by the application root and its menu commands.
enum ShellRoute: Hashable {
    /// Shows the initial welcome screen.
    case welcome
    /// Shows the transcript identified by its session-only chat ID.
    case chat(UUID)
    /// Shows the settings editor.
    case settings
}

/// Describes whether Return should be consumed for sending or left to text input.
enum ComposerReturnDisposition: Equatable {
    /// Consume Return because the current draft can be sent.
    case send
    /// Let the editor or input method process Return normally.
    case ignore
}

/// Resolves a drop against the selected chat and ignores non-file URLs without creating chat state.
/// Returns the selected identity and file URLs, or nil when the drop should be a silent no-op.
func attachmentDropTarget(
    selectedChatID: UUID?,
    urls: [URL]
) -> (chatID: UUID, urls: [URL])? {
    guard let selectedChatID else { return nil }
    let fileURLs = urls.filter { $0.isFileURL }
    guard !fileURLs.isEmpty else { return nil }
    return (selectedChatID, fileURLs)
}

/// One newly observed source delta from an exact assistant receipt.
struct VoiceFeedDelta: Equatable {
    /// Thought or answer channel retained by the source message.
    let source: AudioSpeechSource
    /// UTF-8-safe suffix not emitted during an earlier transcript snapshot.
    let text: String
}

/// Tracks only byte offsets while reading append-only assistant parts, avoiding a second answer-sized copy.
struct VoiceFeedTextCursor {
    private var thoughtByteCount = 0
    private var answerByteCount = 0

    /// Collects newly appended thought and answer suffixes in the source part order.
    mutating func collect(from parts: [MessagePart], maximumDeltaBytes: Int = Int.max) throws -> [VoiceFeedDelta] {
        var deltas: [VoiceFeedDelta] = []
        for part in parts {
            switch part {
            case .thought(let text):
                if let delta = try Self.appendedSuffix(text, after: &thoughtByteCount, source: .thought, maximumBytes: maximumDeltaBytes) {
                    deltas.append(delta)
                    if thoughtByteCount < text.utf8.count { return deltas }
                }
            case .answer(let text):
                if let delta = try Self.appendedSuffix(text, after: &answerByteCount, source: .answer, maximumBytes: maximumDeltaBytes) {
                    deltas.append(delta)
                }
            case .image, .error:
                continue
            }
        }
        return deltas
    }

    /// Returns a valid UTF-8 suffix and advances its source cursor, rejecting a non-append-only revision.
    private static func appendedSuffix(
        _ text: String,
        after byteCount: inout Int,
        source: AudioSpeechSource,
        maximumBytes: Int
    ) throws -> VoiceFeedDelta? {
        let currentCount = text.utf8.count
        guard currentCount >= byteCount else { throw AudioOperationFailure.assistantRequestFailed }
        guard currentCount > byteCount else { return nil }
        let suffixBytes = text.utf8.dropFirst(byteCount)
        if maximumBytes == Int.max {
            guard let suffix = String(bytes: suffixBytes, encoding: .utf8) else { throw AudioOperationFailure.assistantRequestFailed }
            byteCount = currentCount
            return VoiceFeedDelta(source: source, text: suffix)
        }
        var bounded = Array(suffixBytes.prefix(max(4, maximumBytes)))
        // A UTF-8 prefix may cut at most three continuation bytes; never split a scalar.
        while !bounded.isEmpty && String(bytes: bounded, encoding: .utf8) == nil { bounded.removeLast() }
        guard !bounded.isEmpty, let suffix = String(bytes: bounded, encoding: .utf8) else {
            throw AudioOperationFailure.assistantRequestFailed
        }
        byteCount += bounded.count
        return VoiceFeedDelta(source: source, text: suffix)
    }
}

/// Constructs and owns the session's settings, request coordinator and chat store.
/// Chat messages stay in memory; only explicit settings commits reach the repository.
@MainActor
public final class AppShellModel: ObservableObject {
    /// A fresh token invalidates the view tree after mutations in non-observable core stores.
    @Published public private(set) var viewGeneration = UUID()
    /// Current application destination, observed by the root view and shared app commands.
    @Published var route: ShellRoute? = .welcome
    /// Drives the app-owned quit confirmation dialog when the preference requires it.
    @Published var isQuitConfirmationPresented = false
    /// Sanitized local admission failures shown next to the affected chat composer.
    @Published public private(set) var sendErrors: [UUID: String] = [:]

    /// Settings editor and request configuration source for this application session.
    public let settingsStore: SettingsStore
    /// Session-only chat state; this store is never persisted.
    public let chatsStore: ChatsStore
    /// Shared per-session payload account for requests and explicit asset downloads.
    public let memoryBudget: MemoryBudget
    /// Session-only microphone, playback and voice-turn owner.
    let audioController: AudioController
    /// Shared request owner for provider tests, discovery and chat operations.
    public let requestCoordinator: RequestCoordinator
    /// Panel-based explicit asset saving through the same bounded transfer owner.
    let saveCoordinator: SaveCoordinator
    /// Owns only the pasteboard generation written by an explicit Copy action.
    let pasteboardOwner: PasteboardOwner
    /// Keeps one final UI refresh pending after an observed active operation ends.
    /// Session-only automatic reply reading; it never starts a microphone or sends a prompt.
    @Published private(set) var readRepliesChatID: UUID?
    private var readRepliesTask: Task<Void, Never>?
    private var readRepliesSeen = Set<UUID>()
    private var activityWasObserved = false
    private var didEndSession = false
    private var terminationApproved = false

    /// The privacy statement shown on the no-chat welcome screen.
    public static let welcomeMessage = "Chats stay in memory. Files and images are saved only when you choose Save."

    /// Builds `SettingsStore -> RequestCoordinator -> ChatsStore` around an injected settings repository.
    /// Passing a transport is a test seam; no request is made during composition or settings saves.
    public convenience init(
        repository: any ConfigRepository,
        transport: (any StreamTransport)? = nil,
        assetTransfer: (any AssetTransfer)? = nil,
        budget: MemoryBudget = MemoryBudget(),
        initialSettings: AppSettings? = nil,
        includeLocalProviders: Bool = false
    ) {
        self.init(
            repository: repository,
            transport: transport,
            assetTransfer: assetTransfer,
            budget: budget,
            pasteboardOwner: nil,
            initialSettings: initialSettings,
            includeLocalProviders: includeLocalProviders,
            audioController: nil
        )
    }

    /// Adds the injectable pasteboard seam used by in-process privacy tests.
    init(
        repository: any ConfigRepository,
        transport: (any StreamTransport)? = nil,
        assetTransfer: (any AssetTransfer)? = nil,
        budget: MemoryBudget = MemoryBudget(),
        pasteboardOwner: PasteboardOwner?,
        initialSettings: AppSettings? = nil,
        includeLocalProviders: Bool = false,
        audioController: AudioController? = nil
    ) {
        let settings = SettingsStore(repository: repository, initialSettings: initialSettings,
                                     includeLocalProviders: includeLocalProviders)
        settings.loadFromRepository()
        budget.setLimit(bytes: Int64(settings.current.sessionMemoryLimitMiB) * 1024 * 1024)
        let coordinator: RequestCoordinator
        if let transport, let assetTransfer {
            coordinator = RequestCoordinator(transport: transport, assetTransfer: assetTransfer, budget: budget)
        } else if let transport {
            coordinator = RequestCoordinator(transport: transport, budget: budget)
        } else if let assetTransfer {
            coordinator = RequestCoordinator(assetTransfer: assetTransfer, budget: budget)
        } else {
            coordinator = RequestCoordinator(budget: budget)
        }
        self.settingsStore = settings
        self.memoryBudget = budget
        self.requestCoordinator = coordinator
        let audioTransport = transport ?? EphemeralStreamTransport()
        self.audioController = audioController ?? AudioController(
            client: AudioProviderClient(transport: audioTransport, budget: budget),
            budget: budget
        )
        self.saveCoordinator = SaveCoordinator(requestCoordinator: coordinator, memoryBudget: budget)
        self.pasteboardOwner = pasteboardOwner ?? PasteboardOwner.shared
        self.chatsStore = ChatsStore(
            requestBuilding: RequestBuilder(),
            settingsProvider: { settings.current },
            engine: coordinator,
            budget: budget
        )
        self.lastSpeakThoughts = settings.committed.speakThoughts
        self.audioController.setVoiceModeThoughtVoicingEnabled(settings.committed.speakThoughts, chatID: UUID())
        self.chatsStore.onTaskCompleted = { [weak self] duration in
            guard let self else { return }
            let settings = self.settingsStore.current
            if settings.completionBeepEnabled && duration >= Double(settings.completionBeepAfterSeconds) {
                CompletionSound.shared.play()
            }
        }
    }

    /// Creates and selects a new empty conversation without requiring a configured endpoint.
    @discardableResult
    public func newChat() -> UUID {
        ImagePreviewController.shared.dismiss()
        stopAudioBeforeLeaving(chatID: chatsStore.selectedChatID)
        let id = chatsStore.newChat()
        refresh()
        return id
    }

    /// Creates a new chat and publishes its route for both menu and in-window navigation.
    func openNewChat() {
        route = .chat(newChat())
    }

    /// Removes a chat and routes to a fresh automatically named empty chat.
    @discardableResult
    func clearChatAndStartNew(_ id: UUID) -> UUID {
        let previous = chatsStore.chats.first { $0.id == id }
        deleteChat(id)
        let replacement = newChat()
        if let previous {
            chatsStore.setSelection(chatID: replacement, providerID: previous.providerID, modelID: previous.modelID)
            chatsStore.setImageProvider(chatID: replacement, providerID: previous.imageProviderID)
            refresh()
        }
        route = .chat(replacement)
        return replacement
    }

    /// One-time destination consumed by the provider editor after draft creation.
    var modelDestination: (provider: UUID, model: String)?

    /// Publishes the Settings destination for the app menu and in-window navigation.
    func openSettings(for chat: Chat? = nil) {
        modelDestination = nil
        if let chat, let provider = chat.providerID, let model = chat.modelID {
            modelDestination = (provider, model)
        }
        route = .settings
    }

    /// Selects an existing conversation and refreshes the visible shell.
    public func selectChat(_ id: UUID) {
        if chatsStore.selectedChatID != id {
            ImagePreviewController.shared.dismiss()
            stopAudioBeforeLeaving(chatID: chatsStore.selectedChatID)
        }
        chatsStore.select(chatID: id)
        refresh()
    }

    /// Removes a conversation and returns the shell to Welcome when no chat remains selected.
    public func deleteChat(_ id: UUID) {
        ImagePreviewController.shared.dismiss()
        stopAudioBeforeLeaving(chatID: id)
        audioController.removeChatSelection(chatID: id)
        chatsStore.deleteChat(chatID: id)
        refresh()
    }

    /// Ends Voice Mode work when leaving its chat while preserving unrelated background requests.
    private func stopAudioBeforeLeaving(chatID: UUID?) {
        guard let chatID else { return }
        disableReadReplies(chatID: chatID)
        if audioController.isVoiceModeActive(chatID: chatID) {
            stopAudio(chatID: chatID)
        } else {
            audioController.stop(chatID: chatID)
        }
    }

    /// Trims and applies a manual title, refreshing only when its visible title changes.
    @discardableResult
    func renameChat(chatID: UUID, name: String) -> Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let previousName = chatsStore.chats.first(where: { $0.id == chatID })?.title
        let didRename = chatsStore.rename(chatID: chatID, name: trimmedName)
        // A same-name rename still marks the title as manual, but needs no sidebar rebuild.
        if didRename, previousName != trimmedName { refresh() }
        return didRename
    }

    /// Attempts to send the selected draft and returns the core's local admission result.
    @discardableResult
    public func send(chatID: UUID) -> SendResult {
        if audioController.isVoiceModeActive(chatID: chatID) {
            let receipt = chatsStore.sendWithReceipt(chatID: chatID)
            recordSendResult(receipt.result, chatID: chatID)
            if receipt.userMessageID != nil, receipt.assistantMessageID != nil,
               receipt.result == .started || receipt.result == .queued {
                _ = audioController.enqueueVoiceTurn(receipt)
            }
            refresh()
            return receipt.result
        }
        let result = chatsStore.send(chatID: chatID)
        recordSendResult(result, chatID: chatID)
        refresh()
        return result
    }

    /// Retries a failed captured operation and presents local blockers beside the composer.
    @discardableResult
    public func retryChat(chatID: UUID) -> SendResult {
        let result = chatsStore.retry(chatID: chatID)
        recordSendResult(result, chatID: chatID)
        refresh()
        return result
    }

    /// Regenerates the chosen reply, or latest result, from its snapshot or explicit current-settings choice.
    @discardableResult
    public func regenerateChat(chatID: UUID, messageID: UUID? = nil, useCurrentSettings: Bool = false) -> SendResult {
        let result = chatsStore.regenerate(chatID: chatID, messageID: messageID, useCurrentSettings: useCurrentSettings)
        recordSendResult(result, chatID: chatID)
        refresh()
        return result
    }

    /// Starts prompt-only image generation while leaving the chat draft and attachments pending.
    @discardableResult
    public func generateImage(chatID: UUID, size: String? = nil) -> SendResult {
        let result = chatsStore.generateImage(chatID: chatID, size: size)
        recordSendResult(result, chatID: chatID)
        refresh()
        return result
    }

    /// Generates from an explicit reply or selected substring without altering the pending composer.
    @discardableResult
    public func generateImage(chatID: UUID, prompt: String, size: String? = nil) -> SendResult {
        let result = chatsStore.generateImage(chatID: chatID, prompt: prompt, size: size)
        recordSendResult(result, chatID: chatID)
        refresh()
        return result
    }

    /// Clears a conversation through the store's cancellation and asset-release path.
    public func resetChat(chatID: UUID) {
        disableReadReplies(chatID: chatID)
        audioController.stop(chatID: chatID)
        chatsStore.resetChat(chatID: chatID)
        sendErrors[chatID] = nil
        refresh()
    }

    /// Runs an explicit synthetic, potentially billable provider test without adding a chat turn.
    public func testProviderConnection(providerID: UUID) async -> ProviderConnectionTestResult {
        guard settingsStore.networkingEnabled,
              let provider = settingsStore.draftSettings.providers.first(where: { $0.id == providerID }) else {
            return .failed("Review settings validation messages and select a provider before testing.")
        }
        let tester = ProviderConnectionTest(coordinator: requestCoordinator)
        return await tester.run(provider: provider, settings: settingsStore.draftSettings)
    }

    /// Runs an explicit billable image test and discards its validated output bytes.
    public func testImageProvider(providerID: UUID? = nil) async -> ProviderConnectionTestResult {
        guard settingsStore.networkingEnabled,
              let provider = providerID.map({ settingsStore.imageProviderDraft(id: $0) }) ?? settingsStore.imageProviderDraft else {
            return .failed("Review settings validation messages and configure an image provider before testing.")
        }
        let tester = ProviderConnectionTest(coordinator: requestCoordinator)
        return await tester.runImageProvider(provider, settings: settingsStore.draftSettings)
    }

    /// Builds a redacted, no-network preview for the currently edited chat provider.
    public func providerConnectionPreview(providerID: UUID) -> ProviderConnectionPreview? {
        guard settingsStore.networkingEnabled,
              let provider = settingsStore.draftSettings.providers.first(where: { $0.id == providerID }) else { return nil }
        return ProviderConnectionTest(coordinator: requestCoordinator).preview(provider: provider, settings: settingsStore.draftSettings)
    }

    /// Builds a redacted, no-network preview for the configured image test request.
    public func imageProviderPreview(providerID: UUID? = nil) -> ProviderConnectionPreview? {
        guard settingsStore.networkingEnabled,
              let provider = providerID.map({ settingsStore.imageProviderDraft(id: $0) }) ?? settingsStore.imageProviderDraft else { return nil }
        return ProviderConnectionTest(coordinator: requestCoordinator).previewImageProvider(provider, settings: settingsStore.draftSettings)
    }

    /// Fetches a catalog after an explicit request without changing model membership; selected entries receive refreshed metadata.
    public func discoverProviderModels(providerID: UUID) async throws -> ModelDiscoveryResult {
        guard settingsStore.issues.isEmpty,
              let provider = settingsStore.draftSettings.providers.first(where: { $0.id == providerID }) else {
            throw ModelDiscoveryError.transport("invalid-settings")
        }
        let result = try await requestCoordinator.discoverModels(provider: provider)
        guard settingsStore.draftSettings.providers.first(where: { $0.id == providerID }) == provider else {
            throw ModelDiscoveryError.transport("provider-edited-during-discovery")
        }
        // Refresh metadata only for curated entries; discovery never selects new IDs or drops missing ones.
        let metadata = Dictionary(uniqueKeysWithValues: result.models.map { ($0.id, $0) })
        settingsStore.updateDraft { settings in
            guard let index = settings.providers.firstIndex(where: { $0.id == providerID }) else { return }
            settings.providers[index].models = provider.models.map { metadata[$0.id] ?? $0 }
        }
        refresh()
        return result
    }

    /// Returns the visible, sanitized local admission message for one chat.
    public func sendError(chatID: UUID) -> String? { sendErrors[chatID] }

    /// Routes a failed result to the view without placing it in persisted settings or transcript context.
    private func recordSendResult(_ result: SendResult, chatID: UUID) {
        switch result {
        case .started, .queued:
            // Even a request that finishes before the first timer tick needs a terminal refresh.
            activityWasObserved = true
            sendErrors[chatID] = nil
        case .busy:
            sendErrors[chatID] = "This chat is already busy; wait for it to finish or stop it."
        case .noSelection:
            sendErrors[chatID] = "Choose a chat-capable provider and model before sending."
        case .empty:
            sendErrors[chatID] = "Enter a message or attach at least one file before sending."
        case .localError(let message):
            sendErrors[chatID] = message
        }
    }

    /// Allows Return to submit or queue when the selection and nonblank-draft gates enable Send.
    /// Marked text and Shift are supplied by the focused editor so native composition and newlines stay intact.
    func composerReturnDisposition(
        chatID: UUID,
        hasMarkedText: Bool,
        shiftIsDown: Bool
    ) -> ComposerReturnDisposition {
        guard !hasMarkedText, !shiftIsDown,
              let chat = chatsStore.chats.first(where: { $0.id == chatID }),
              chatSelectionValid(chat, in: settingsStore.current),
              (!chat.draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !chat.draft.attachments.isEmpty) else {
            return .ignore
        }
        return .send
    }

    /// Stops active chat or audio work for this chat and refreshes; idle chats remain untouched.
    @discardableResult
    public func stopChat(chatID: UUID) -> Bool {
        let hasChatOperation = chatsStore.activeOperations[chatID] != nil
        let hasAudioOperation = audioController.isBusy(chatID: chatID)
        let hadReadReplies = readRepliesChatID == chatID
        disableReadReplies(chatID: chatID)
        guard hasChatOperation || hasAudioOperation || hadReadReplies else { return false }
        if hasAudioOperation { audioController.stop(chatID: chatID) }
        if hasChatOperation { chatsStore.stop(chatID: chatID) }
        refresh()
        return true
    }

    /// Toggles Dictate capture or finishes its current utterance for transcription.
    public func toggleDictation(chatID: UUID) {
        guard chatsStore.selectedChatID == chatID,
              chatsStore.chats.contains(where: { $0.id == chatID }) else { return }
        if audioController.isRequestingDictation(chatID: chatID) {
            audioController.stop(chatID: chatID)
            refresh()
            return
        }
        if audioController.isRecordingDictation(chatID: chatID) {
            audioController.finishUtterance(chatID: chatID)
            refresh()
            return
        }
        let settings = settingsStore.committed
        let provider = audioController.selectedProvider(kind: .stt, chatID: chatID, settings: settings)
        audioController.startDictation(
            chatID: chatID,
            provider: provider,
            networkingEnabled: settingsStore.networkingEnabled,
            onTranscript: { [weak self] targetChatID, transcript in
                self?.appendDictationTranscript(transcript, chatID: targetChatID)
            }
        )
        refresh()
    }

    /// Starts or stops continuous Voice Mode after validating the selected chat and provider configuration.
    public func toggleVoiceMode(chatID: UUID) {
        if readRepliesChatID == chatID { disableReadReplies(chatID: chatID); audioController.stop(chatID: chatID) }
        guard chatsStore.selectedChatID == chatID,
              chatsStore.chats.contains(where: { $0.id == chatID }) else { return }
        if audioController.isVoiceModeActive(chatID: chatID) {
            stopAudio(chatID: chatID)
            return
        }
        guard let chat = chatsStore.chats.first(where: { $0.id == chatID }) else {
            return
        }
        guard settingsStore.networkingEnabled, chatSelectionValid(chat, in: settingsStore.committed) else {
            audioController.showFailure(chatID: chatID, message: "Select a chat provider and model before starting Voice Mode.")
            refresh()
            return
        }
        let settings = settingsStore.committed
        let stt = audioController.selectedProvider(kind: .stt, chatID: chatID, settings: settings)
        let tts = audioController.selectedProvider(kind: .tts, chatID: chatID, settings: settings)
        audioController.startVoiceMode(
            chatID: chatID,
            sttProvider: stt,
            ttsProvider: tts,
            networkingEnabled: settingsStore.networkingEnabled,
            submitTranscript: { [weak self] targetChatID, transcript in
                guard let self else {
                    return TextSubmissionReceipt(result: .localError("The application session has ended."))
                }
                guard settingsStore.networkingEnabled,
                      let targetChat = chatsStore.chats.first(where: { $0.id == targetChatID }),
                      chatSelectionValid(targetChat, in: settingsStore.committed) else {
                    let receipt = TextSubmissionReceipt(result: .localError("Select a chat provider and model before sending recognized speech."))
                    recordSendResult(receipt.result, chatID: targetChatID)
                    refresh()
                    return receipt
                }
                let receipt = chatsStore.submitText(chatID: targetChatID, text: transcript)
                recordSendResult(receipt.result, chatID: targetChatID)
                refresh()
                return receipt
            },
            awaitAssistant: { [weak self] targetChatID, receipt, generation, emit in
                guard let self else { throw CancellationError() }
                return try await waitForVoiceReceipt(
                    chatID: targetChatID, receipt: receipt, generation: generation, emit: emit
                )
            }
        )
        refresh()
    }

    /// Toggles microphone-free reading of current/future LLM replies; already completed history is not replayed.
    public func toggleReadReplies(chatID: UUID) {
        if readRepliesChatID == chatID { stopAudio(chatID: chatID); return }
        guard chatsStore.selectedChatID == chatID,
              let chat = chatsStore.chats.first(where: { $0.id == chatID }) else { return }
        let tts = audioController.selectedProvider(kind: .tts, chatID: chatID, settings: settingsStore.committed)
        guard settingsStore.networkingEnabled, let tts, tts.validationIssues.isEmpty else {
            audioController.showFailure(chatID: chatID, message: "Choose a valid text-to-speech provider before reading replies.")
            return
        }
        if audioController.isVoiceModeActive(chatID: chatID) { audioController.stop(chatID: chatID) }
        readRepliesChatID = chatID
        readRepliesSeen = Set(chat.messages.filter { $0.state != .sending && $0.state != .queued }.map(\.id))
        readRepliesTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, readRepliesChatID == chatID, chatsStore.selectedChatID == chatID,
                      let current = chatsStore.chats.first(where: { $0.id == chatID }) else { return }
                readRepliesSeen.formIntersection(Set(current.messages.map(\.id)))
                if audioController.status.chatID == chatID && audioController.status.failureMessage != nil {
                    disableReadReplies(chatID: chatID)
                    return
                }
                // Dictate can finish into the composer between replies. Never interrupt its capture or any active reader.
                if audioController.canStartWorkflow,
                   let message = current.messages.first(where: { $0.isSpeakableReply && !readRepliesSeen.contains($0.id) && ($0.state == .sending || $0.state == .completed) }) {
                    readRepliesSeen.insert(message.id)
                    speakAnswer(chatID: chatID, messageID: message.id)
                }
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
        }
        refresh()
    }

    /// Retires the mode before navigation, Stop or termination; current playback is stopped by the caller's existing path.
    private func disableReadReplies(chatID: UUID) {
        guard readRepliesChatID == chatID else { return }
        readRepliesChatID = nil
        readRepliesTask?.cancel()
        readRepliesTask = nil
        readRepliesSeen.removeAll()
    }

    /// Finishes the active utterance without ending Voice Mode.
    public func finishAudioUtterance(chatID: UUID) {
        audioController.finishUtterance(chatID: chatID)
        refresh()
    }

    /// Stops microphone and audio provider/playback work while leaving admitted chat requests running.
    public func stopAudio(chatID: UUID) {
        disableReadReplies(chatID: chatID)
        audioController.stop(chatID: chatID)
        refresh()
    }

    /// Speaks the selected text exactly, regardless of the automatic thought-voicing preference.
    public func speakSelectedText(_ text: String, chatID: UUID, messageID: UUID? = nil) {
        guard chatsStore.selectedChatID == chatID,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let provider = audioController.selectedProvider(kind: .tts, chatID: chatID, settings: settingsStore.committed)
        audioController.speakSegments(
            [AudioSpeechText(source: .selection, text: text)], chatID: chatID, messageID: messageID ?? UUID(),
            provider: provider, networkingEnabled: settingsStore.networkingEnabled
        )
        refresh()
    }

    /// Reads one retained assistant answer and prepends its thought text only when the session option is enabled.
    public func speakAnswer(chatID: UUID, messageID: UUID) {
        guard chatsStore.selectedChatID == chatID,
              let message = chatsStore.chats.first(where: { $0.id == chatID })?.messages.first(where: { $0.id == messageID }),
              message.role == .assistant else { return }
        if message.state == .sending {
            let provider = audioController.selectedProvider(kind: .tts, chatID: chatID, settings: settingsStore.committed)
            audioController.speakFollowing(chatID: chatID, messageID: messageID, provider: provider,
                networkingEnabled: settingsStore.networkingEnabled) { [weak self] generation, emit in
                guard let self else { throw CancellationError() }
                var cursor = VoiceFeedTextCursor()
                while true {
                    try Task.checkCancellation()
                    guard audioController.isCurrentSpeech(chatID: chatID, messageID: messageID, generation: generation),
                          let current = chatsStore.chats.first(where: { $0.id == chatID })?.messages.first(where: { $0.id == messageID }) else {
                        throw CancellationError()
                    }
                    if current.state == .failed || current.state == .stopped { throw AudioOperationFailure.assistantRequestFailed }
                    let deltas = try cursor.collect(from: current.parts, maximumDeltaBytes: 4096)
                    for delta in deltas { try await emit(delta.source, delta.text) }
                    // Completed text may still have several bounded pages left to drain.
                    if current.state == .completed && deltas.isEmpty { return }
                    if deltas.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
                }
            }
            refresh()
            return
        }
        var segments: [AudioSpeechText] = []
        if audioController.voiceModeThoughtVoicingEnabled(chatID: chatID), !message.thoughtText.isEmpty {
            segments.append(AudioSpeechText(source: .thought, text: message.thoughtText))
        }
        if !message.answerText.isEmpty { segments.append(AudioSpeechText(source: .answer, text: message.answerText)) }
        guard segments.contains(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return }
        let provider = audioController.selectedProvider(kind: .tts, chatID: chatID, settings: settingsStore.committed)
        audioController.speakSegments(
            segments, chatID: chatID, messageID: messageID, provider: provider,
            networkingEnabled: settingsStore.networkingEnabled
        )
        refresh()
    }

    /// Stops audio before deleting its owning transcript message, then removes the message through ChatsStore.
    public func deleteMessage(chatID: UUID, messageID: UUID) {
        if audioController.isVoiceModeActive(chatID: chatID) {
            stopAudio(chatID: chatID)
        } else {
            audioController.stop(chatID: chatID, messageID: messageID)
        }
        chatsStore.deleteMessage(chatID: chatID, messageID: messageID)
        refresh()
    }

    /// Appends recognized Dictate text to the latest draft, preserving edits made while recording/transcribing.
    private func appendDictationTranscript(_ transcript: String, chatID: UUID) {
        guard chatsStore.chats.contains(where: { $0.id == chatID }) else { return }
        chatsStore.updateDraft(chatID: chatID) { draft in
            if draft.text.isEmpty { draft.text = transcript }
            else { draft.text += "\n" + transcript }
        }
        refresh()
    }

    /// Feeds appended source deltas from one exact receipt until completion or retirement.
    private func waitForVoiceReceipt(
        chatID: UUID,
        receipt: TextSubmissionReceipt,
        generation: UUID,
        emit: AudioVoiceTextEmitter
    ) async throws -> Bool {
        guard let userMessageID = receipt.userMessageID,
              let assistantMessageID = receipt.assistantMessageID else { return false }
        // Transport already bounds each admitted request; queue and speech backpressure
        // are not response time and must not consume a second independent deadline.
        var cursor = VoiceFeedTextCursor()
        while true {
            try Task.checkCancellation()
            guard audioController.isCurrentVoiceMode(chatID: chatID, generation: generation),
                  let chat = chatsStore.chats.first(where: { $0.id == chatID }),
                  let userMessage = chat.messages.first(where: { $0.id == userMessageID }) else { return false }
            if userMessage.state == .queued {
                try await Task.sleep(nanoseconds: 100_000_000)
                continue
            }
            guard let message = chat.messages.first(where: { $0.id == assistantMessageID }) else {
                if userMessage.state == .failed || userMessage.state == .stopped { return false }
                // A deleted or retired target is not converted into speech from a neighboring answer.
                return false
            }
            for delta in try cursor.collect(from: message.parts) {
                try await emit(delta.source, delta.text)
            }
            switch message.state {
            case .completed: return true
            case .failed, .stopped: throw AudioOperationFailure.assistantRequestFailed
            case .queued, .sending: break
            }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    /// Reports invalid or missing chat selections using the same core validation as Send.
    func chatSelectionNeedsAttention(_ chat: Chat, in settings: AppSettings) -> Bool {
        !chatSelectionValid(chat, in: settings)
    }

    private var lastSpeakThoughts: Bool?

    /// Commits the global checkbox before applying it to current and future speech; failures preserve the prior choice.
    public func saveSpeakThoughts(_ enabled: Bool, chatID: UUID) async {
        do {
            try await settingsStore.persistSpeakThoughts(enabled)
            audioController.setVoiceModeThoughtVoicingEnabled(enabled, chatID: chatID)
        } catch {
            audioController.showFailure(chatID: chatID, message: "Speak thoughts could not be saved: " + error.localizedDescription)
        }
        refresh()
    }

    /// Refreshes the UI after changes made by the non-observable core stores or async operations.
    public func refresh() {
        let saved = settingsStore.committed.speakThoughts
        if lastSpeakThoughts != saved {
            lastSpeakThoughts = saved
            audioController.setVoiceModeThoughtVoicingEnabled(saved, chatID: audioController.status.chatID ?? UUID())
        }
        memoryBudget.setLimit(bytes: Int64(settingsStore.current.sessionMemoryLimitMiB) * 1024 * 1024)
        viewGeneration = UUID()
    }

    /// Refreshes while requests are active and once on the first timer tick after activity ends.
    public func activityTick() {
        recordActivityTick(hasActiveOperations: !chatsStore.activeOperations.isEmpty)
    }

    /// Applies the activity latch independently of transport timing so its transition can be tested without network work.
    func recordActivityTick(hasActiveOperations: Bool) {
        if hasActiveOperations {
            activityWasObserved = true
            refresh()
        } else if activityWasObserved {
            activityWasObserved = false
            refresh()
        }
    }

    /// Requests termination, respecting the current quit-confirmation preference.
    public func requestQuit() {
        requestTermination()
    }

    /// Sends window close and every Quit command through one preference-aware decision.
    public func requestTermination() {
        guard hasSessionContent else {
            terminateSession()
            return
        }
        if settingsStore.current.behavior.quitConfirm {
            isQuitConfirmationPresented = true
        } else {
            terminateSession()
        }
    }

    /// Cancels the visible quit prompt without changing session state.
    public func cancelQuit() {
        isQuitConfirmationPresented = false
    }

    /// Ends the RAM-only session once, then asks AppKit to terminate the process.
    public func confirmQuitAndTerminate() {
        isQuitConfirmationPresented = false
        terminationApproved = true
        endSessionOnce()
        NSApp.terminate(nil)
    }

    /// Reports whether the app has RAM-only chat state that the close/quit confirmation protects.
    public var hasSessionContent: Bool {
        !chatsStore.chats.isEmpty || !chatsStore.activeOperations.isEmpty ||
            settingsStore.draft.map { $0 != settingsStore.committed } == true
    }

    /// Allows AppKit to close the window only after the shared termination decision is confirmed.
    public var isTerminationApproved: Bool { terminationApproved }

    /// Calls the core end-session hook at most once across quit and window-close paths.
    public func endSessionOnce() {
        guard !didEndSession else { return }
        didEndSession = true
        if let chatID = readRepliesChatID { disableReadReplies(chatID: chatID) }
        audioController.endSession()
        chatsStore.endSession()
        pasteboardOwner.clearOwnedIfUnchanged()
    }

    /// Ends the session and terminates immediately when the quit-confirmation preference is disabled.
    private func terminateSession() {
        terminationApproved = true
        endSessionOnce()
        NSApp.terminate(nil)
    }
}

/// SwiftUI executable entry point and app-level Quit menu integration.
@main
@MainActor
struct ForgetfulChatApplication: App {
    @StateObject private var shell: AppShellModel
    /// Keeps SIGTERM routed through the ordinary session cleanup and AppKit termination path.
    private let terminationSignalSource: DispatchSourceSignal

    /// Creates the production shell and turns SIGTERM into normal session cleanup and termination.
    init() {
        let shellModel = AppShellModel(repository: FileConfigRepository(),
                                      initialSettings: LocalProviderPresets.settings,
                                      includeLocalProviders: true)
        _shell = StateObject(wrappedValue: shellModel)
        signal(SIGTERM, SIG_IGN)
        let signalSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        signalSource.setEventHandler {
            Task { @MainActor in
                shellModel.endSessionOnce()
                NSApp.terminate(nil)
            }
        }
        signalSource.resume()
        terminationSignalSource = signalSource
    }

    /// Presents one native application window and replaces the default Quit action with the preference-aware flow.
    var body: some Scene {
        Window("", id: "main") {
            ApplicationRoot(shell: shell)
                .frame(minWidth: 760, minHeight: 480)
        }
        .defaultSize(width: 1100, height: 720)
        .commands {
            CommandGroup(replacing: .appTermination) {
                Button("Quit ForgetfulChat") { shell.requestQuit() }
                    .keyboardShortcut("q")
            }
            CommandGroup(replacing: .newItem) {
                Button("New Chat") { shell.openNewChat() }
                    .keyboardShortcut("n")
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings") { shell.openSettings() }
                    .keyboardShortcut(",")
            }
        }
    }
}

/// Wraps a view in a window-wide file-drop destination and a noninteractive target highlight.
private struct WindowAttachmentDropSurface<Content: View>: View {
    /// App shell content that receives file drops across its full presented area.
    let content: Content
    /// Tracks the platform's current drop-target state for this window surface.
    @Binding var isTargeted: Bool
    /// Handles the offered file URLs and reports whether this surface accepted the drop.
    let onDrop: ([URL]) -> Bool

    /// Creates a file-drop surface around the supplied view hierarchy.
    init(
        isTargeted: Binding<Bool>,
        onDrop: @escaping ([URL]) -> Bool,
        @ViewBuilder content: () -> Content
    ) {
        self._isTargeted = isTargeted
        self.onDrop = onDrop
        self.content = content()
    }

    /// Applies the drop destination and overlays the highlight without intercepting clicks.
    var body: some View {
        content
            .overlay(alignment: .top) {
                dropHighlight
            }
            .dropDestination(for: URL.self, action: { urls, _ in
                onDrop(urls)
            }, isTargeted: { isTargeted = $0 })
    }

    /// Displays a border and prompt only while the system targets this drop surface.
    @ViewBuilder
    private var dropHighlight: some View {
        if isTargeted {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.accentColor, lineWidth: 4)
                    .padding(4)
                VStack {
                    Text("Drop files to attach")
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: Capsule())
                    Spacer(minLength: 0)
                }
                .padding(.top, 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
            .accessibilityIdentifier("attachment-drop-target")
        }
    }
}

/// Sidebar navigation and detail routing for Welcome, chat transcripts and settings.
@MainActor
private struct ApplicationRoot: View {
    @ObservedObject var shell: AppShellModel
    /// Tracks whether the window-wide drop destination should show its highlight.
    @State private var isDropTargeted = false
    @State private var pendingDeleteChatID: UUID?
    @State private var editingChatID: UUID?
    @State private var renameDraft = ""
    @FocusState private var renameFieldFocused: Bool

    /// Rebuilds the split-view shell and owns inline rename state and focus for chat rows.
    var body: some View {
        let _ = shell.viewGeneration
        let appearance = shell.settingsStore.appearanceValues
        WindowAttachmentDropSurface(
            isTargeted: $isDropTargeted,
            onDrop: handleAttachmentDrop
        ) {
            NavigationSplitView {
                sidebarContent
            } detail: {
                detailContent
            }
            .toolbar(.hidden, for: .windowToolbar)
        .preferredColorScheme(appColorScheme(appearance.colorScheme))
        .font(.system(size: appearance.uiSize))
        .environment(\.pasteboardOwner, shell.pasteboardOwner)
        .alert("Quit ForgetfulChat?", isPresented: $shell.isQuitConfirmationPresented) {
            Button("Cancel", role: .cancel) { shell.cancelQuit() }
            Button("Quit", role: .destructive) { shell.confirmQuitAndTerminate() }
                .keyboardShortcut(.defaultAction)
        } message: {
            Text("All chat content and unsaved drafts will be discarded.")
        }
        .confirmationDialog("Delete Chat?", isPresented: Binding(
            get: { pendingDeleteChatID != nil },
            set: { if !$0 { pendingDeleteChatID = nil } }
        ), titleVisibility: .visible) {
            Button("Delete Chat", role: .destructive) {
                guard let chatID = pendingDeleteChatID else { return }
                deleteChatRow(chatID)
                pendingDeleteChatID = nil
            }
            Button("Cancel", role: .cancel) { pendingDeleteChatID = nil }
        } message: {
            Text("This chat and its in-memory content will be deleted.")
        }
        .background(WindowCloseObserver(shell: shell).frame(width: 0, height: 0))
        .onReceive(Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()) { _ in
            DispatchQueue.main.async { shell.activityTick() }
        }
        // Menu commands and view controls share this route, so navigation always releases stale rename focus.
        .onChange(of: shell.route) { _, _ in cancelRename() }
        .onChange(of: shell.chatsStore.chats.map(\.id)) { _, chatIDs in
            if let editingChatID, !chatIDs.contains(editingChatID) { cancelRename() }
        }
        .onChange(of: shell.chatsStore.selectedChatID) { _, selectedChatID in
            if let editingChatID, editingChatID != selectedChatID { cancelRename() }
        }
        }
    }

    /// Builds chat and settings navigation without coupling it to the routed detail view.
    private var sidebarContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .frame(width: 20, height: 20)
                    .accessibilityHidden(true)
                Text("ForgetfulChat")
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Chats")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.top, 6)
                    Button(action: createChat) {
                        Label("New Chat", systemImage: "plus")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .padding(.leading, 8)
                    .accessibilityIdentifier("sidebar-new-chat")
                    ForEach(shell.chatsStore.chats) { chat in
                        chatSidebarRow(for: chat)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)

            Divider()
            HStack(spacing: 8) {
                Button {
                    shell.openSettings()
                } label: {
                    Label("Settings", systemImage: "gearshape")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sidebar-settings")
                AppearanceToggle(shell: shell)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .navigationSplitViewColumnWidth(min: 190, ideal: 230)
    }

    /// Resolves the current route, falling back to Welcome if its chat no longer exists.
    @ViewBuilder
    private var detailContent: some View {
        switch shell.route ?? .welcome {
        case .welcome:
            WelcomeView(onNewChat: createChat)
        case .chat(let id):
            if shell.chatsStore.chats.contains(where: { $0.id == id }) {
                ChatDetailView(shell: shell, audioController: shell.audioController, chatID: id) {
                    shell.openSettings()
                }
            } else {
                WelcomeView(onNewChat: createChat)
            }
        case .settings:
            SettingsView(shell: shell) { shell.route = .welcome }
        }
    }

    /// Admits only file URLs for the selected chat and refreshes after the store finishes processing them.
    private func handleAttachmentDrop(_ urls: [URL]) -> Bool {
        guard let target = attachmentDropTarget(
            selectedChatID: shell.chatsStore.selectedChatID,
            urls: urls
        ) else { return false }
        Task { @MainActor in
            _ = await shell.chatsStore.attach(chatID: target.chatID, urls: target.urls)
            shell.refresh()
        }
        return true
    }

    /// Builds one sidebar row with explicit rename/delete icons and chat selection.
    private func chatSidebarRow(for chat: Chat) -> some View {
        HStack(spacing: 8) {
            if editingChatID == chat.id {
                renameEditorRow(for: chat)
            } else {
                Button { selectSidebarChat(chat.id) } label: {
                    Label(chat.title, systemImage: shell.route == .chat(chat.id)
                        ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right")
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open chat: \(chat.title)")
                .accessibilityIdentifier("chat-open-button-\(chat.id.uuidString)")
                HStack(spacing: 8) {
                    Button { beginRename(chat) } label: { Image(systemName: "pencil") }
                        .reliableHelp("Rename chat").accessibilityLabel("Rename chat: \(chat.title)")
                        .accessibilityIdentifier("chat-rename-button-\(chat.id.uuidString)")
                    Button { requestChatDeletion(chat.id) } label: { Image(systemName: "trash") }
                        .reliableHelp("Delete chat").accessibilityLabel("Delete chat: \(chat.title)")
                        .accessibilityIdentifier("chat-delete-button-\(chat.id.uuidString)")
                }.buttonStyle(.borderless).font(.caption)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 6)
                .fill(shell.route == .chat(chat.id) ? Color.accentColor.opacity(0.14) : .clear)
        }
        .accessibilityIdentifier("chat-row-\(chat.id.uuidString)")
    }

    /// Uses the saved deletion preference; draft Settings changes never affect chat deletion.
    private func requestChatDeletion(_ id: UUID) {
        if shell.settingsStore.current.confirmBeforeDeleting { pendingDeleteChatID = id }
        else { deleteChatRow(id) }
    }

    /// Deletes a sidebar chat and keeps navigation and rename state consistent.
    private func deleteChatRow(_ id: UUID) {
        if editingChatID == id { cancelRename() }
        let wasCurrent = shell.route == .chat(id)
        shell.deleteChat(id)
        if wasCurrent { shell.route = shell.chatsStore.selectedChatID.map(ShellRoute.chat) ?? .welcome }
    }

    /// Builds the inline title editor for the sidebar row currently being renamed.
    private func renameEditorRow(for chat: Chat) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: shell.route == .chat(chat.id) ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                TextField("Chat name", text: Binding(
                    get: { renameDraft },
                    set: { renameDraft = $0 }
                ))
                    .textFieldStyle(.plain)
                    .focused($renameFieldFocused)
                    .accessibilityLabel("Chat name")
                    .accessibilityIdentifier("chat-rename-field")
                    .onSubmit { commitRename() }
                    .onExitCommand { cancelRename() }
            }
        }
        .padding(.vertical, 4)
    }

    /// Selects the requested sidebar chat and cancels an edit on a different row before routing.
    private func selectSidebarChat(_ chatID: UUID) {
        if editingChatID != chatID { cancelRename() }
        shell.selectChat(chatID)
        shell.route = .chat(chatID)
    }

    /// Starts editing a chat's current title and focuses the prefilled inline field.
    private func beginRename(_ chat: Chat) {
        guard let currentChat = shell.chatsStore.chats.first(where: { $0.id == chat.id }) else { return }
        editingChatID = currentChat.id
        renameDraft = currentChat.title
        renameFieldFocused = true
    }

    /// Trims and commits the active title edit; invalid input exits editing and leaves the stored title untouched.
    private func commitRename() {
        guard let chatID = editingChatID else { return }
        let trimmedName = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard shell.renameChat(chatID: chatID, name: trimmedName) else {
            clearRenameEditingState()
            return
        }
        clearRenameEditingState()
    }

    /// Cancels the active inline edit without changing the chat title.
    private func cancelRename() {
        clearRenameEditingState()
    }

    /// Removes editor state and releases keyboard focus after commit, cancellation or deletion.
    private func clearRenameEditingState() {
        renameFieldFocused = false
        editingChatID = nil
        renameDraft = ""
    }

    /// Creates a chat and makes its transcript the active detail view, ending any sidebar edit first.
    private func createChat() {
        cancelRename()
        shell.openNewChat()
    }
}

/// Exact no-chat privacy notice and the primary action for a new session.
struct WelcomeView: View {
    let onNewChat: () -> Void

    /// Displays the approved welcome copy without creating or restoring a chat.
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "bubble.left.and.bubble.right")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
            Text("Welcome to ForgetfulChat")
                .font(.largeTitle.weight(.semibold))
            Text(AppShellModel.welcomeMessage)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 420)
            Button("New Chat", action: onNewChat)
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }
}

/// Installs the shared termination coordinator as the main window's close delegate.
private struct WindowCloseObserver: NSViewRepresentable {
    @ObservedObject var shell: AppShellModel

    /// Creates a hidden AppKit view whose window becomes the close-observation point.
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { context.coordinator.attach(view.window) }
        return view
    }

    /// Reattaches after SwiftUI moves the representable to a replacement window.
    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { context.coordinator.attach(view.window) }
    }

    /// Creates the delegate that owns the app-specific close behavior.
    func makeCoordinator() -> WindowDelegate {
        WindowDelegate(shell: shell)
    }

    /// NSWindow delegate for main-window close cleanup and process termination.
    @MainActor
    final class WindowDelegate: NSObject, NSWindowDelegate {
        private let shell: AppShellModel
        private weak var attachedWindow: NSWindow?

        /// Retains the shell while observing one native window.
        init(shell: AppShellModel) { self.shell = shell }

        /// Attaches once to a concrete window without replacing a different window's delegate.
        func attach(_ window: NSWindow?) {
            guard let window, attachedWindow !== window else { return }
            attachedWindow = window
            window.isRestorable = false
            window.delegate = self
        }

        /// Sends close through the same confirmation and cleanup coordinator as every Quit action.
        func windowShouldClose(_ sender: NSWindow) -> Bool {
            guard shell.isTerminationApproved else {
                shell.requestTermination()
                return false
            }
            return true
        }
    }
}

/// Converts the public appearance facade into SwiftUI's system, light or dark window preference.
func appColorScheme(_ choice: String) -> ColorScheme? {
    switch choice {
    case "light": .light
    case "dark": .dark
    default: nil
    }
}
