// App-shell contract tests for RAM-only composition, configuration boundaries and lifecycle behavior.
import Foundation
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Verifies the user-facing shell seam without launching AppKit or performing network requests.
@MainActor
struct AppShellTests {
    /// Creates isolated shell storage and optionally injects a scripted transport for deterministic testing.
    private func makeShell(settings: AppSettings? = nil, transport: (any StreamTransport)? = nil) throws -> (AppShellModel, URL) {
        let supportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ForgetfulChat-AppShellTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: supportDirectory,
            withIntermediateDirectories: false
        )
        let repository: any ConfigRepository
        if let settings { repository = TestSettingsRepository(settings) }
        else { repository = FileConfigRepository(supportDirectory: supportDirectory) }
        return (AppShellModel(repository: repository, transport: transport), supportDirectory)
    }

    /// Catalog discovery uses one GET and leaves the curated list, overrides and default untouched.
    @Test func fetchingCatalogDoesNotSelectModels() async throws {
        var provider = ProviderConfig(baseURL: "https://models.example.test/v1")
        provider.models = [ModelEntry(id: "chosen", isManual: true)]
        provider.selectedModelID = "chosen"
        provider.modelOverrides["chosen"] = ModelOverride(temperature: 0.4)
        var settings = AppSettings.initial
        settings.providers = [provider]
        let body = Data(#"{"data":[{"id":"chosen","max_model_len":32768},{"id":"available"}]}"#.utf8)
        let transport = ScriptedTransport(response: .init(chunks: [.init(data: body)]))
        let (shell, directory) = try makeShell(settings: settings, transport: transport)
        defer { removeSupportDirectory(directory) }
        shell.settingsStore.beginDraft()
        let before = shell.settingsStore.draftSettings
        let result = try await shell.discoverProviderModels(providerID: provider.id)
        #expect(Set(result.models.map(\.id)) == ["chosen", "available"])
        var refreshed = before
        refreshed.providers[0].models[0].reportedContextWindow = 32768
        #expect(shell.settingsStore.draftSettings == refreshed)
        #expect(shell.settingsStore.committed == before)
        #expect(transport.requests.count == 1)
        #expect(transport.requests.first?.method == "GET")
        #expect(transport.requests.first?.body == nil)
    }

    /// Removes the per-test repository directory, including any unexpected files created by the shell.
    private func removeSupportDirectory(_ directory: URL) {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Confirms that composing the shell against an absent config neither creates a chat nor writes defaults.
    @Test
    func compositionDoesNotCreateChatOrPersistDefaults() throws {
        let (shell, supportDirectory) = try makeShell()
        defer { removeSupportDirectory(supportDirectory) }

        let entries = try FileManager.default.contentsOfDirectory(atPath: supportDirectory.path)
        #expect(shell.chatsStore.chats.isEmpty)
        #expect(entries.isEmpty)
    }

    /// Locks the exact privacy statement shared by the welcome screen and its public app-shell constant.
    @Test
    func welcomeMessageHasExactPrivacyText() {
        #expect(AppShellModel.welcomeMessage == "Chats stay in memory. Files and images are saved only when you choose Save.")
    }

    /// Confirms that an empty provider configuration does not prevent creating a RAM-only chat.
    @Test
    func newChatWorksWithoutAConfiguredEndpoint() throws {
        let (shell, supportDirectory) = try makeShell()
        defer { removeSupportDirectory(supportDirectory) }

        #expect(shell.settingsStore.current.providers.isEmpty)
        let chatID = shell.newChat()
        #expect(shell.chatsStore.chats.count == 1)
        #expect(shell.chatsStore.selectedChatID == chatID)
        #expect(shell.chatsStore.chats.first?.messages.isEmpty == true)
        #expect(shell.chatsStore.chats.first?.providerID == nil)
    }

    /// Keeps provider edits in the draft and makes a refused ordinary Send visible without network work.
    @Test
    func unsavedProviderDraftCannotEnableNetworkAndFailureIsVisible() throws {
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: []))
        let (shell, supportDirectory) = try makeShell(transport: transport)
        defer { removeSupportDirectory(supportDirectory) }
        let model = ModelEntry(id: "synthetic-unsaved-model", chat: .supported)
        var provider = makePickerProvider(models: [model])
        provider.baseURL = "https://api.example.invalid/v1"
        provider.selectedModelID = model.id

        shell.settingsStore.beginDraft()
        shell.settingsStore.updateDraft { $0.providers = [provider] }
        shell.settingsStore.beginDraft()
        #expect(shell.settingsStore.draftSettings.providers.map(\.id) == [provider.id])
        #expect(shell.settingsStore.current.providers.isEmpty)

        let chatID = shell.newChat()
        shell.chatsStore.setSelection(chatID: chatID, providerID: provider.id, modelID: model.id)
        shell.chatsStore.updateDraft(chatID: chatID) { $0.text = "A request using uncommitted settings" }
        #expect(shell.send(chatID: chatID) == .noSelection)
        #expect(shell.sendError(chatID: chatID) == "Choose a chat-capable provider and model before sending.")
        #expect(transport.requests.isEmpty)
    }

    /// Confirms a Send-enabled draft is admitted only for unmodified Return outside IME composition.
    @Test
    func composerReturnDispositionMatchesSendGateAndEditorState() throws {
        let model = ModelEntry(id: "synthetic-return-model", chat: .supported)
        var provider = makePickerProvider(models: [model])
        provider.selectedModelID = model.id
        var settings = AppSettings.initial
        settings.providers = [provider]
        let (shell, supportDirectory) = try makeShell(settings: settings)
        defer { removeSupportDirectory(supportDirectory) }
        let chat = makeSelectedChat(shell: shell, providerID: provider.id, modelID: model.id)
        shell.chatsStore.updateDraft(chatID: chat.id) { $0.text = "A local Return test" }

        #expect(shell.composerReturnDisposition(
            chatID: chat.id,
            hasMarkedText: false,
            shiftIsDown: false
        ) == .send)
        #expect(shell.composerReturnDisposition(
            chatID: chat.id,
            hasMarkedText: true,
            shiftIsDown: false
        ) == .ignore)
        #expect(shell.composerReturnDisposition(
            chatID: chat.id,
            hasMarkedText: false,
            shiftIsDown: true
        ) == .ignore)

        shell.chatsStore.updateDraft(chatID: chat.id) { $0.text = " \n\t " }
        #expect(shell.composerReturnDisposition(
            chatID: chat.id,
            hasMarkedText: false,
            shiftIsDown: false
        ) == .ignore)

        let unselectedChatID = shell.newChat()
        shell.chatsStore.setSelection(chatID: unselectedChatID, providerID: nil, modelID: nil)
        shell.chatsStore.updateDraft(chatID: unselectedChatID) { $0.text = "No provider selection" }
        #expect(shell.composerReturnDisposition(
            chatID: unselectedChatID,
            hasMarkedText: false,
            shiftIsDown: false
        ) == .ignore)
        #expect(shell.composerReturnDisposition(
            chatID: UUID(),
            hasMarkedText: false,
            shiftIsDown: false
        ) == .ignore)
    }

    /// Allows an attachment-only draft through the identical Return/Send gate and sends its content.
    @Test
    func attachmentOnlyDraftCanBeSent() async throws {
        let doneEvent = "data: [DONE]\r\n\r\n"
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: [
            CoordinatorScriptedChunk(data: Data(doneEvent.utf8))
        ]))
        let model = ModelEntry(id: "synthetic-attachment-only-model", chat: .supported)
        var provider = makePickerProvider(models: [model])
        provider.baseURL = "https://api.example.invalid/v1"
        provider.selectedModelID = model.id
        var settings = AppSettings.initial
        settings.providers = [provider]
        let (shell, supportDirectory) = try makeShell(settings: settings, transport: transport)
        defer { removeSupportDirectory(supportDirectory) }
        let chat = makeSelectedChat(shell: shell, providerID: provider.id, modelID: model.id)
        let fileURL = supportDirectory.appendingPathComponent("attachment-only.txt")
        try Data("attachment-only synthetic content".utf8).write(to: fileURL)

        let attached = await shell.chatsStore.attach(chatID: chat.id, urls: [fileURL])
        #expect(attached.attachments.count == 1)
        #expect(shell.composerReturnDisposition(chatID: chat.id, hasMarkedText: false, shiftIsDown: false) == .send)
        #expect(shell.send(chatID: chat.id) == .started)

        for _ in 0..<200 where shell.chatsStore.activeOperations[chat.id] != nil {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(shell.chatsStore.activeOperations[chat.id] == nil)
        #expect(transport.requests.count == 1)
        #expect(String(decoding: transport.requests[0].body ?? Data(), as: UTF8.self).contains("attachment-only synthetic content"))
    }

    /// Exercises the pure thought-disclosure matrix for streaming, terminal and manually overridden turns.
    @Test
    func thoughtDisclosureDecisionMatrix() {
        #expect(messageStateIsSending(.sending))
        #expect(!messageStateIsTerminal(.sending))
        #expect(thoughtDisclosureShouldInitiallyExpand(state: .sending, hasThought: true))
        #expect(!thoughtDisclosureShouldInitiallyExpand(state: .sending, hasThought: false))
        #expect(!thoughtDisclosureShouldAutoCollapse(state: .sending, hasManualOverride: false))

        for terminalState in [MessageState.completed, .stopped, .failed] {
            #expect(messageStateIsTerminal(terminalState))
            #expect(thoughtDisclosureShouldInitiallyExpand(state: terminalState, hasThought: true))
            #expect(!thoughtDisclosureShouldInitiallyExpand(state: terminalState, hasThought: true, hideByDefault: true))
            #expect(thoughtDisclosureIsAvailable(hasThought: true))
            #expect(!thoughtDisclosureShouldAutoCollapse(state: terminalState, hasManualOverride: false))
            #expect(!thoughtDisclosureShouldAutoCollapse(state: terminalState, hasManualOverride: true))
        }
    }

    /// Covers sticky manual pause, gesture-linked bottom rearming, momentum rejection and explicit Jump.
    @Test
    func transcriptAutoFollowDecisionMatrix() {
        let middle = TranscriptScrollGeometry(bottomY: 340, viewportHeight: 700, contentHeight: 1_600)
        let exactBottom = TranscriptScrollGeometry(bottomY: 700, viewportHeight: 700, contentHeight: 1_600)
        let looseNearBottom = TranscriptScrollGeometry(bottomY: 780, viewportHeight: 700, contentHeight: 1_600)
        let overscrolledBottom = TranscriptScrollGeometry(bottomY: 690, viewportHeight: 700, contentHeight: 1_600)
        let shortTranscript = TranscriptScrollGeometry(bottomY: 120, viewportHeight: 700, contentHeight: 300)
        var follow = TranscriptAutoFollowState()
        #expect(follow.isFollowing)
        #expect(exactBottom.isAtBottom)
        #expect(!looseNearBottom.isAtBottom)
        #expect(!overscrolledBottom.isAtBottom)
        #expect(shortTranscript.isAtBottom)

        _ = follow.observe(.init(direction: .down, phase: .momentum), geometry: exactBottom)
        #expect(follow.isFollowing)

        _ = follow.observe(.init(direction: .up, phase: .direct), geometry: exactBottom)
        #expect(!follow.isFollowing)
        _ = follow.observeGeometry(exactBottom, isScrollPositionUpdate: false)
        #expect(!follow.isFollowing)

        _ = follow.observe(.init(direction: .down, phase: .momentum), geometry: exactBottom)
        #expect(!follow.isFollowing)

        _ = follow.observe(.init(direction: .down, phase: .discrete), geometry: middle)
        _ = follow.observeGeometry(looseNearBottom, isScrollPositionUpdate: true)
        #expect(!follow.isFollowing)

        _ = follow.observe(.init(direction: .down, phase: .discrete), geometry: middle)
        _ = follow.observeGeometry(middle, isScrollPositionUpdate: false)
        #expect(!follow.isFollowing)
        let resumedAtBottom = follow.observeGeometry(exactBottom, isScrollPositionUpdate: true)
        #expect(resumedAtBottom)
        #expect(follow.isFollowing)

        _ = follow.observe(.init(direction: .up, phase: .direct), geometry: exactBottom)
        _ = follow.observeGeometry(middle, isScrollPositionUpdate: true)
        _ = follow.observe(.init(direction: .down, phase: .direct), geometry: middle)
        #expect(!follow.isFollowing)
        _ = follow.observe(.init(direction: .down, phase: .momentum), geometry: exactBottom)
        #expect(follow.isFollowing)

        follow.jumpToLatest()
        #expect(follow.isFollowing)
    }

    /// Return submits another queued request while the selected chat is busy.
    @Test
    func composerReturnCanQueueDuringActiveSelectedChatOperation() async throws {
        let delayedEvent = "data: [DONE]\\r\\n\\r\\n"
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: [
            CoordinatorScriptedChunk(data: Data(delayedEvent.utf8), delayNanoseconds: 5_000_000_000)
        ]))
        let model = ModelEntry(id: "synthetic-busy-return-model", chat: .supported)
        var provider = makePickerProvider(models: [model])
        provider.baseURL = "https://api.example.invalid/v1"
        provider.selectedModelID = model.id
        var settings = AppSettings.initial
        settings.providers = [provider]
        let (shell, supportDirectory) = try makeShell(settings: settings, transport: transport)
        defer { removeSupportDirectory(supportDirectory) }
        let chat = makeSelectedChat(shell: shell, providerID: provider.id, modelID: model.id)
        shell.chatsStore.updateDraft(chatID: chat.id) { $0.text = "Start request" }

        #expect(shell.chatsStore.send(chatID: chat.id) == .started)
        #expect(shell.chatsStore.activeOperations[chat.id] != nil)
        shell.chatsStore.updateDraft(chatID: chat.id) { $0.text = "Next line remains a draft" }
        #expect(shell.composerReturnDisposition(
            chatID: chat.id,
            hasMarkedText: false,
            shiftIsDown: false
        ) == .send)

        #expect(shell.stopChat(chatID: chat.id))
        for _ in 0..<200 where shell.chatsStore.activeOperations[chat.id] != nil {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(shell.chatsStore.activeOperations[chat.id] == nil)
    }

    /// Verifies the New Chat command creates, selects and routes to a fresh RAM-only conversation.
    @Test
    func openNewChatSelectsAndRoutesToFreshChat() throws {
        let (shell, supportDirectory) = try makeShell()
        defer { removeSupportDirectory(supportDirectory) }

        #expect(shell.route == .welcome)
        shell.openNewChat()
        guard let route = shell.route, case .chat(let chatID) = route else {
            Issue.record("The New Chat command did not publish a chat route.")
            return
        }
        #expect(shell.chatsStore.selectedChatID == chatID)
        #expect(shell.chatsStore.chats.contains(where: { $0.id == chatID }))
    }

    /// Verifies the pure drop gate accepts selected-chat file URLs and silently ignores other inputs.
    @Test
    func attachmentDropDecisionMatrixAndNoSelectionNoOp() throws {
        let (shell, supportDirectory) = try makeShell()
        defer { removeSupportDirectory(supportDirectory) }

        let firstFile = URL(fileURLWithPath: "/synthetic/first.txt")
        let secondFile = URL(fileURLWithPath: "/synthetic/second.txt")
        let remoteURL = try #require(URL(string: "https://example.invalid/remote.txt"))
        let selectedChatID = UUID()

        #expect(shell.chatsStore.selectedChatID == nil)
        #expect(attachmentDropTarget(selectedChatID: nil, urls: [firstFile])?.chatID == nil)
        #expect(attachmentDropTarget(selectedChatID: selectedChatID, urls: [])?.chatID == nil)
        #expect(attachmentDropTarget(selectedChatID: selectedChatID, urls: [remoteURL])?.chatID == nil)

        let mixedDecision = attachmentDropTarget(
            selectedChatID: selectedChatID,
            urls: [firstFile, remoteURL, secondFile]
        )
        #expect(mixedDecision?.chatID == selectedChatID)
        #expect(mixedDecision?.urls == [firstFile, secondFile])
        #expect(shell.chatsStore.chats.isEmpty)
        #expect(shell.chatsStore.selectedChatID == nil)
    }

    /// Drops a real UTF-8 fixture and a directory through ChatsStore, checking basename-only state, rejection and dismissal.
    @Test
    func attachmentDropStoresTextByBasenameAndRejectsDirectory() async throws {
        let (shell, supportDirectory) = try makeShell()
        defer { removeSupportDirectory(supportDirectory) }

        let fixtureDirectory = supportDirectory.appendingPathComponent("attachment-fixtures", isDirectory: true)
        try FileManager.default.createDirectory(at: fixtureDirectory, withIntermediateDirectories: false)
        let textURL = fixtureDirectory.appendingPathComponent("meeting-notes.txt")
        try Data("Synthetic UTF-8 attachment contents".utf8).write(to: textURL)
        let directoryURL = fixtureDirectory.appendingPathComponent("unsupported-folder", isDirectory: true)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: false)

        let chatID = shell.newChat()
        let outcome = await shell.chatsStore.attach(chatID: chatID, urls: [textURL, directoryURL])
        let chat = try #require(shell.chatsStore.chats.first(where: { $0.id == chatID }))

        #expect(outcome.attachments.count == 1)
        #expect(outcome.rejections.count == 1)
        #expect(!outcome.wasCancelled)
        #expect(chat.draft.attachments.map(\.fileName) == ["meeting-notes.txt"])
        #expect(!chat.draft.attachments[0].fileName.contains("/"))
        #expect(chat.draft.rejections.map(\.fileName) == ["unsupported-folder"])
        #expect(!chat.draft.rejections[0].fileName.contains("/"))
        #expect(!chat.draft.rejections[0].reason.isEmpty)

        let dismissedRejectionID = chat.draft.rejections[0].id
        shell.chatsStore.dismissRejection(dismissedRejectionID, chatID: chatID)
        #expect(shell.chatsStore.chats.first(where: { $0.id == chatID })?.draft.rejections.isEmpty == true)
    }

    /// Confirms the store removes one attachment ID and preserves the others.
    @Test
    func attachmentChipRemovalFiltersOnlyTheRequestedIdentity() async throws {
        let (shell, supportDirectory) = try makeShell()
        defer { removeSupportDirectory(supportDirectory) }

        let fixtureDirectory = supportDirectory.appendingPathComponent("attachment-fixtures", isDirectory: true)
        try FileManager.default.createDirectory(at: fixtureDirectory, withIntermediateDirectories: false)
        let firstURL = fixtureDirectory.appendingPathComponent("first.txt")
        let secondURL = fixtureDirectory.appendingPathComponent("second.txt")
        try Data("First synthetic UTF-8 file".utf8).write(to: firstURL)
        try Data("Second synthetic UTF-8 file".utf8).write(to: secondURL)

        let chatID = shell.newChat()
        _ = await shell.chatsStore.attach(chatID: chatID, urls: [firstURL, secondURL])
        let attachedChat = try #require(shell.chatsStore.chats.first(where: { $0.id == chatID }))
        #expect(attachedChat.draft.attachments.count == 2)
        let removedID = attachedChat.draft.attachments[0].id
        let preservedAttachment = attachedChat.draft.attachments[1]

        shell.chatsStore.removeAttachment(removedID, chatID: chatID)
        let updatedChat = try #require(shell.chatsStore.chats.first(where: { $0.id == chatID }))
        #expect(updatedChat.draft.attachments.map(\.id) == [preservedAttachment.id])
        #expect(updatedChat.draft.attachments.map(\.fileName) == [preservedAttachment.fileName])
    }

    /// Verifies the app-level Settings command publishes the shared Settings route.
    @Test
    func openSettingsPublishesSettingsRoute() throws {
        let (shell, supportDirectory) = try makeShell()
        defer { removeSupportDirectory(supportDirectory) }

        #expect(shell.route == .welcome)
        shell.openSettings()
        #expect(shell.route == .settings)
    }

    /// Verifies a trimmed manual rename updates the title and permanently disables automatic naming.
    @Test
    func renameChatAppliesTrimmedTitleAndMarksItManual() throws {
        let (shell, supportDirectory) = try makeShell()
        defer { removeSupportDirectory(supportDirectory) }
        let chatID = shell.newChat()

        #expect(shell.renameChat(chatID: chatID, name: "  Release plan \n"))
        let renamedChat = shell.chatsStore.chats.first(where: { $0.id == chatID })
        #expect(renamedChat?.title == "Release plan")
        #expect(renamedChat?.manuallyNamed == true)
    }

    /// Keeps a same-name manual rename from needlessly rebuilding sidebar controls.
    @Test
    func renameChatWithSameTitleMarksManualWithoutRefreshing() throws {
        let (shell, supportDirectory) = try makeShell()
        defer { removeSupportDirectory(supportDirectory) }
        let chatID = shell.newChat()
        let generation = shell.viewGeneration
        guard let originalTitle = shell.chatsStore.chats.first(where: { $0.id == chatID })?.title else {
            Issue.record("The new chat has no generated title.")
            return
        }

        #expect(shell.renameChat(chatID: chatID, name: originalTitle))
        #expect(shell.viewGeneration == generation)
        #expect(shell.chatsStore.chats.first(where: { $0.id == chatID })?.manuallyNamed == true)
    }

    /// Verifies whitespace-only input is rejected without changing the existing title or manual-name flag.
    @Test
    func renameChatRejectsWhitespaceAndPreservesTitle() throws {
        let (shell, supportDirectory) = try makeShell()
        defer { removeSupportDirectory(supportDirectory) }
        let chatID = shell.newChat()
        let originalChat = shell.chatsStore.chats.first(where: { $0.id == chatID })!

        #expect(!shell.renameChat(chatID: chatID, name: " \n\t "))
        let unchangedChat = shell.chatsStore.chats.first(where: { $0.id == chatID })
        #expect(unchangedChat?.title == originalChat.title)
        #expect(unchangedChat?.manuallyNamed == originalChat.manuallyNamed)
    }

    /// Verifies a missing chat ID is rejected without affecting any existing conversation.
    @Test
    func renameChatRejectsUnknownChatID() throws {
        let (shell, supportDirectory) = try makeShell()
        defer { removeSupportDirectory(supportDirectory) }
        let existingChatID = shell.newChat()
        let existingTitle = shell.chatsStore.chats.first(where: { $0.id == existingChatID })?.title

        #expect(!shell.renameChat(chatID: UUID(), name: "Unused title"))
        #expect(shell.chatsStore.chats.count == 1)
        #expect(shell.chatsStore.chats.first?.id == existingChatID)
        #expect(shell.chatsStore.chats.first?.title == existingTitle)
    }

    /// Confirms a draft without provider/model selection is rejected locally with no messages or active request.
    @Test
    func sendWithoutSelectionIsNotAcceptedAndStartsNoRequest() throws {
        let (shell, supportDirectory) = try makeShell()
        defer { removeSupportDirectory(supportDirectory) }

        let chatID = shell.newChat()
        shell.chatsStore.updateDraft(chatID: chatID) { $0.text = "A local-only draft" }
        let result = shell.send(chatID: chatID)

        #expect(result == .noSelection)
        #expect(shell.chatsStore.chats.first?.messages.isEmpty == true)
        #expect(shell.chatsStore.activeOperations.isEmpty)
    }

    /// Stops an active scripted stream and verifies its partial answer remains in the stopped terminal state.
    @Test
    func stopChatCancelsDelayedStreamAndRetainsPartialAnswer() async throws {
        let partialEvent = #"data: {"choices":[{"index":0,"delta":{"content":"partial answer"},"finish_reason":null}]}"# + "\r\n\r\n"
        let doneEvent = "data: [DONE]\r\n\r\n"
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: [
            CoordinatorScriptedChunk(data: Data(partialEvent.utf8)),
            CoordinatorScriptedChunk(data: Data(doneEvent.utf8), delayNanoseconds: 5_000_000_000)
        ]))
        let model = ModelEntry(id: "synthetic-stop-model", chat: .supported)
        var provider = makePickerProvider(models: [model])
        provider.baseURL = "https://api.example.invalid/v1"
        provider.selectedModelID = model.id
        var settings = AppSettings.initial
        settings.providers = [provider]
        let (shell, supportDirectory) = try makeShell(settings: settings, transport: transport)
        defer { removeSupportDirectory(supportDirectory) }

        let chatID = shell.newChat()
        shell.chatsStore.setSelection(chatID: chatID, providerID: provider.id, modelID: model.id)
        shell.chatsStore.updateDraft(chatID: chatID) { $0.text = "A scripted stop request" }
        #expect(shell.chatsStore.send(chatID: chatID) == .started)

        var receivedPartialAnswer = false
        for _ in 0..<200 {
            let assistant = shell.chatsStore.chats
                .first(where: { $0.id == chatID })?.messages.last(where: { $0.role == .assistant })
            if assistant?.answerText == "partial answer" {
                receivedPartialAnswer = true
                break
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        guard receivedPartialAnswer else {
            Issue.record("The scripted stream did not deliver its partial answer before the bounded wait expired.")
            return
        }
        #expect(shell.chatsStore.activeOperations[chatID] != nil)
        #expect(transport.requests.count == 1)

        let generationBeforeStop = shell.viewGeneration
        #expect(shell.stopChat(chatID: chatID))
        #expect(shell.viewGeneration != generationBeforeStop)

        var reachedStoppedTerminalState = false
        for _ in 0..<200 {
            let assistant = shell.chatsStore.chats
                .first(where: { $0.id == chatID })?.messages.last(where: { $0.role == .assistant })
            if shell.chatsStore.activeOperations[chatID] == nil,
               let assistant,
               case .stopped = assistant.state {
                reachedStoppedTerminalState = true
                break
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(reachedStoppedTerminalState)

        guard let stoppedAssistant = shell.chatsStore.chats
            .first(where: { $0.id == chatID })?.messages.last(where: { $0.role == .assistant }) else {
            Issue.record("The stopped assistant message was not retained in the chat.")
            return
        }
        if case .stopped = stoppedAssistant.state {
            // The state enum intentionally stays non-Equatable; pattern matching checks this terminal case.
        } else {
            Issue.record("Stopping the stream must leave the assistant message in the stopped state.")
        }
        #expect(shell.chatsStore.activeOperations[chatID] == nil)
        #expect(stoppedAssistant.answerText == "partial answer")
        #expect(stoppedAssistant.error == nil)
    }

    /// Confirms stopping an idle chat leaves its model state and refresh generation unchanged.
    @Test
    func stopWithoutActiveOperationIsANoOp() throws {
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: []))
        let (shell, supportDirectory) = try makeShell(transport: transport)
        defer { removeSupportDirectory(supportDirectory) }

        let chatID = shell.newChat()
        shell.chatsStore.updateDraft(chatID: chatID) { $0.text = "Keep this draft" }
        let beforeChat = try #require(shell.chatsStore.chats.first(where: { $0.id == chatID }))
        let beforeTitle = beforeChat.title
        let beforeDraft = beforeChat.draft.text
        let beforeMessageIDs = beforeChat.messages.map(\.id)
        let beforeGeneration = shell.viewGeneration

        #expect(!shell.stopChat(chatID: chatID))

        let afterChat = try #require(shell.chatsStore.chats.first(where: { $0.id == chatID }))
        #expect(afterChat.title == beforeTitle)
        #expect(afterChat.draft.text == beforeDraft)
        #expect(afterChat.messages.map(\.id) == beforeMessageIDs)
        #expect(shell.chatsStore.selectedChatID == chatID)
        #expect(shell.chatsStore.activeOperations[chatID] == nil)
        #expect(shell.viewGeneration == beforeGeneration)
        #expect(transport.requests.isEmpty)
    }

    /// Confirms endSession invalidates active state and clears all chats and the selected-chat route.
    @Test
    func endSessionClearsChatContentAndSelection() throws {
        let (shell, supportDirectory) = try makeShell()
        defer { removeSupportDirectory(supportDirectory) }

        let firstChatID = shell.newChat()
        shell.chatsStore.updateDraft(chatID: firstChatID) { $0.text = "Unsaved RAM-only draft" }
        _ = shell.newChat()
        shell.chatsStore.endSession()

        #expect(shell.chatsStore.chats.isEmpty)
        #expect(shell.chatsStore.selectedChatID == nil)
        #expect(shell.chatsStore.activeOperations.isEmpty)
        #expect(shell.chatsStore.send(chatID: firstChatID) == .localError("This session has ended."))
    }

    /// Confirms the default quit preference presents a prompt and canceling it preserves the session.
    @Test
    func defaultQuitConfirmationCanBeCancelled() throws {
        let (shell, supportDirectory) = try makeShell()
        defer { removeSupportDirectory(supportDirectory) }

        _ = shell.newChat()
        #expect(shell.settingsStore.current.behavior.quitConfirm)
        shell.requestQuit()
        #expect(shell.isQuitConfirmationPresented)
        shell.cancelQuit()
        #expect(!shell.isQuitConfirmationPresented)
        #expect(shell.chatsStore.chats.count == 1)
    }

    /// A reply completed before the first timer tick still invalidates the visible waiting state.
    @Test
    func fastReplyRefreshesOnFirstIdleTick() async throws {
        let event = #"data: {"choices":[{"index":0,"delta":{"content":"fast reply"},"finish_reason":"stop"}]}"#
        let stream = event + "\n\ndata: [DONE]\n\n"
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: [
            CoordinatorScriptedChunk(data: Data(stream.utf8))
        ]))
        let model = ModelEntry(id: "synthetic-fast-reply", chat: .supported)
        var provider = makePickerProvider(models: [model])
        provider.baseURL = "https://api.example.invalid/v1"
        provider.selectedModelID = model.id
        var settings = AppSettings.initial
        settings.providers = [provider]
        let (shell, supportDirectory) = try makeShell(settings: settings, transport: transport)
        defer { removeSupportDirectory(supportDirectory) }

        let chatID = shell.newChat()
        shell.chatsStore.setSelection(chatID: chatID, providerID: provider.id, modelID: model.id)
        shell.chatsStore.updateDraft(chatID: chatID) { $0.text = "A fast scripted request" }
        try #require(shell.send(chatID: chatID) == .started)
        let waitingGeneration = shell.viewGeneration
        for _ in 0..<200 {
            if shell.chatsStore.activeOperations[chatID] == nil { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        try #require(shell.chatsStore.activeOperations[chatID] == nil)
        #expect(shell.chatsStore.chats.first?.messages.last?.answerText == "fast reply")

        shell.activityTick()
        let terminalGeneration = shell.viewGeneration
        #expect(terminalGeneration != waitingGeneration)
        shell.activityTick()
        #expect(shell.viewGeneration == terminalGeneration)
    }

    /// Exercises idle suppression, repeated active refreshes and the single refresh on the first idle tick.
    @Test
    func activityTicksRefreshOnlyDuringAndOnceAfterActivity() throws {
        let (shell, supportDirectory) = try makeShell()
        defer { removeSupportDirectory(supportDirectory) }

        let initialGeneration = shell.viewGeneration
        shell.activityTick()
        #expect(shell.viewGeneration == initialGeneration)

        shell.recordActivityTick(hasActiveOperations: true)
        let firstActiveGeneration = shell.viewGeneration
        #expect(firstActiveGeneration != initialGeneration)
        shell.recordActivityTick(hasActiveOperations: true)
        let secondActiveGeneration = shell.viewGeneration
        #expect(secondActiveGeneration != firstActiveGeneration)

        shell.recordActivityTick(hasActiveOperations: false)
        let finalGeneration = shell.viewGeneration
        #expect(finalGeneration != secondActiveGeneration)
        shell.recordActivityTick(hasActiveOperations: false)
        #expect(shell.viewGeneration == finalGeneration)
    }

    /// Builds a provider fixture without credentials or any network configuration side effects.
    private func makePickerProvider(models: [ModelEntry]) -> ProviderConfig {
        var provider = ProviderConfig(name: "Synthetic picker provider")
        provider.models = models
        return provider
    }

    /// Creates a RAM-only chat with a selected provider/model for selection-state tests.
    private func makeSelectedChat(shell: AppShellModel, providerID: UUID, modelID: String) -> Chat {
        let chatID = shell.newChat()
        shell.chatsStore.setSelection(chatID: chatID, providerID: providerID, modelID: modelID)
        return shell.chatsStore.chats.first(where: { $0.id == chatID })!
    }

    /// All configured models remain eligible in list order regardless of capability metadata.
    @Test
    func eligibleModelsIncludeAllCapabilitiesInListOrder() {
        let provider = makePickerProvider(models: [
            ModelEntry(id: "unknown", name: "Unknown model", chat: .unknown),
            ModelEntry(id: "unsupported", chat: .unsupported),
            ModelEntry(id: "supported", name: "Supported model", chat: .supported)
        ])

        let eligible = chatEligibleModels(in: provider)
        #expect(eligible.map(\.id) == ["unknown", "unsupported", "supported"])
        #expect(eligible.count == 3)
    }

    /// Capability overrides retain metadata without excluding configured models.
    @Test
    func modelOverrideCanChangeChatEligibility() {
        var provider = makePickerProvider(models: [ModelEntry(id: "override-model", chat: .unsupported)])
        #expect(chatEligibleModels(in: provider).map(\.id) == ["override-model"])

        var override = ModelOverride.empty
        override.capabilities = ModelCapabilities(chat: .supported, vision: nil, imageGeneration: nil)
        provider.modelOverrides["override-model"] = override
        #expect(chatEligibleModels(in: provider).map(\.id) == ["override-model"])
    }

    /// Detects a selected provider removed from committed settings and preserves local Send validation.
    @Test
    func missingProviderRequiresReselectionAfterProviderDeletion() throws {
        let (shell, supportDirectory) = try makeShell()
        defer { removeSupportDirectory(supportDirectory) }
        let model = ModelEntry(id: "synthetic-chat-model", chat: .supported)
        let provider = makePickerProvider(models: [model])
        let chat = makeSelectedChat(shell: shell, providerID: provider.id, modelID: model.id)
        var settings = AppSettings.initial
        settings.providers = [provider]
        #expect(!shell.chatSelectionNeedsAttention(chat, in: settings))

        settings.providers.removeAll(where: { $0.id == provider.id })
        #expect(shell.chatSelectionNeedsAttention(chat, in: settings))
        #expect(!chatSelectionValid(chat, in: settings))
    }

    /// Detects a selected model removed while its provider remains in committed settings.
    @Test
    func missingProviderRequiresReselectionAfterModelDeletion() throws {
        let (shell, supportDirectory) = try makeShell()
        defer { removeSupportDirectory(supportDirectory) }
        let model = ModelEntry(id: "synthetic-chat-model", chat: .supported)
        let provider = makePickerProvider(models: [model])
        let chat = makeSelectedChat(shell: shell, providerID: provider.id, modelID: model.id)
        var settings = AppSettings.initial
        settings.providers = [provider]
        #expect(!shell.chatSelectionNeedsAttention(chat, in: settings))

        settings.providers[0].models.removeAll(where: { $0.id == model.id })
        #expect(shell.chatSelectionNeedsAttention(chat, in: settings))
        #expect(!chatSelectionValid(chat, in: settings))
    }
}

/// Read-only loaded-settings repository used to prove requests never consume an editor draft.
private final class TestSettingsRepository: ConfigRepository, @unchecked Sendable {
    private let settings: AppSettings

    /// Loads one immutable synthetic configuration without writing test settings to disk.
    init(_ settings: AppSettings) { self.settings = settings }
    func load() -> ConfigLoadState { .loaded(settings) }
    func save(_ settings: AppSettings) async throws {}
    func resetToDefaults() async throws {}
    func cleanStaleTempFiles() {}
}
