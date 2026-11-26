// ChatsStoreTests.swift — deterministic lifecycle and isolation checks for MainActor chat state.
import Foundation
import Testing
@testable import ForgetfulChat

/// Exercises the chat-store state machine with synthetic providers and a replayable engine.
@MainActor
struct ChatsStoreTests {
    /// Allocates a supported synthetic chat model for settings fixtures.
    private func provider(_ id: UUID = UUID(), models: [String] = ["model-a"]) -> ProviderConfig {
        var result = ProviderConfig(id: id, name: "Synthetic")
        result.models = models.map { ModelEntry(id: $0, chat: .supported) }
        return result
    }

    /// Builds a store whose settings and engine can be inspected or changed by each test.
    private func makeStore(
        settings: AppSettings,
        builder: RecordingRequestBuilder = RecordingRequestBuilder(),
        engine: MockOperationEngine? = nil
    ) -> (ChatsStore, RecordingRequestBuilder, MockOperationEngine) {
        let operationEngine = engine ?? MockOperationEngine()
        let store = ChatsStore(requestBuilding: builder, settingsProvider: { settings }, engine: operationEngine)
        return (store, builder, operationEngine)
    }

    /// Adds a synthetic text draft without changing rejected-attachment state.
    private func enterText(_ text: String, in store: ChatsStore, chatID: UUID) {
        store.updateDraft(chatID: chatID) { $0.text = text }
    }

    /// Identifies a message state without requiring production state enums to conform to Equatable.
    private func hasState(_ message: Message, _ expected: MessageState) -> Bool {
        switch (message.state, expected) {
        case (.sending, .sending), (.completed, .completed), (.stopped, .stopped), (.failed, .failed): true
        default: false
        }
    }

    /// Builds a synthetic JSON body whose canonical encoding has exactly the requested byte count.
    private func encodedBody(ofSize size: Int) throws -> [String: JSONValue] {
        let empty: [String: JSONValue] = ["payload": .string("")]
        let overhead = try RequestBuilder().encode(empty).count
        let body: [String: JSONValue] = ["payload": .string(String(repeating: "x", count: size - overhead))]
        #expect(try RequestBuilder().encode(body).count == size)
        return body
    }

    /// Creates an isolated temporary directory for synthetic attachment fixtures.
    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ForgetfulChatTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Writes UTF-8 test content to a synthetic local file with the supplied extension-bearing name.
    private func writeSyntheticFile(_ contents: String, named name: String, in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data(contents.utf8).write(to: url, options: .atomic)
        return url
    }

    /// Verifies dropped content is appended to only its target draft without changing text or another chat.
    @Test func testAttachCommitsAcceptedFilesOnlyToTargetDraft() async throws {
        var settings = AppSettings.initial
        settings.providers = [provider()]
        let (store, _, _) = makeStore(settings: settings)
        let targetChatID = store.newChat()
        let otherChatID = store.newChat()
        enterText("target draft", in: store, chatID: targetChatID)
        enterText("other draft", in: store, chatID: otherChatID)
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try writeSyntheticFile("synthetic attachment text", named: "sample.txt", in: directory)

        let outcome = await store.attach(chatID: targetChatID, urls: [url])

        #expect(outcome.attachments.count == 1)
        #expect(outcome.rejections.isEmpty)
        #expect(!outcome.wasCancelled)
        #expect(store.chats[0].draft.text == "target draft")
        #expect(store.chats[0].draft.attachments.map(\.fileName) == ["sample.txt"])
        #expect(store.chats[1].draft.text == "other draft")
        #expect(store.chats[1].draft.attachments.isEmpty)
    }

    /// Confirms each drop replaces prior rejection chips and a later clean drop clears them.
    @Test func testAttachReplacesRejectionsWithLatestDrop() async throws {
        let (store, _, _) = makeStore(settings: .initial)
        let chatID = store.newChat()
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let older = try writeSyntheticFile("old", named: "older.unsupported", in: directory)
        let newer = try writeSyntheticFile("new", named: "newer.unsupported", in: directory)
        let accepted = try writeSyntheticFile("clean", named: "clean.txt", in: directory)

        let first = await store.attach(chatID: chatID, urls: [older])
        #expect(first.rejections.map(\.fileName) == ["older.unsupported"])
        let second = await store.attach(chatID: chatID, urls: [newer])
        #expect(second.rejections.map(\.fileName) == ["newer.unsupported"])
        #expect(store.chats[0].draft.rejections.map(\.fileName) == ["newer.unsupported"])
        let third = await store.attach(chatID: chatID, urls: [accepted])
        #expect(third.rejections.isEmpty)
        #expect(store.chats[0].draft.rejections.isEmpty)
        #expect(store.chats[0].draft.attachments.map(\.fileName) == ["clean.txt"])
    }

    /// Confirms missing chats and an ended session return empty results without processing or committing.
    @Test func testAttachIsNoOpForMissingChatAndEndedSession() async {
        let (store, _, _) = makeStore(settings: .initial)
        let chatID = store.newChat()
        enterText("preserved draft", in: store, chatID: chatID)
        let missing = await store.attach(chatID: UUID(), urls: [URL(fileURLWithPath: "/synthetic/missing.txt")])
        #expect(missing.attachments.isEmpty)
        #expect(missing.rejections.isEmpty)
        #expect(!missing.wasCancelled)
        #expect(store.chats[0].draft.text == "preserved draft")

        store.endSession()
        let ended = await store.attach(chatID: chatID, urls: [URL(fileURLWithPath: "/synthetic/missing.txt")])
        #expect(ended.attachments.isEmpty)
        #expect(ended.rejections.isEmpty)
        #expect(!ended.wasCancelled)
        #expect(store.chats.isEmpty)
    }

    /// Confirms pre-cancellation stops admission and returns no newly accepted chips.
    @Test func testAttachCancellationBeforeAdmissionReturnsEmptyOutcome() async {
        let (store, _, _) = makeStore(settings: .initial)
        let chatID = store.newChat()
        let task = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            return await store.attach(chatID: chatID, urls: [URL(fileURLWithPath: "/synthetic/not-read.txt")])
        }

        let outcome = await task.value

        #expect(outcome.wasCancelled)
        #expect(outcome.attachments.isEmpty)
        #expect(outcome.rejections.isEmpty)
        #expect(store.chats[0].draft.attachments.isEmpty)
    }

    /// Rejects an oversized encoded snapshot before creating messages or consuming draft text and attachments.
    @Test func testSendRejectsOversizedEncodedBodyAndPreservesDraft() throws {
        var settings = AppSettings.initial
        settings.providers = [provider()]
        let builder = RecordingRequestBuilder(body: try encodedBody(ofSize: Limits.requestBodyMaxBytes + 1))
        let (store, _, engine) = makeStore(settings: settings, builder: builder)
        let chatID = store.newChat()
        enterText("synthetic draft marker", in: store, chatID: chatID)
        let chip = Attachment(id: UUID(), kind: .note(fileName: "synthetic.txt", sizeBytes: 1), reservedBytes: 1)
        store.updateDraft(chatID: chatID) { $0.attachments = [chip] }

        guard case .localError(let message) = store.send(chatID: chatID) else {
            Issue.record("Expected an oversized request to fail locally")
            return
        }
        #expect(message.contains("10 MiB"))
        #expect(!message.contains("synthetic draft marker"))
        #expect(!message.contains("synthetic.txt"))
        #expect(!message.contains("/"))
        #expect(store.chats[0].draft.text == "synthetic draft marker")
        #expect(store.chats[0].draft.attachments.map(\.id) == [chip.id])
        #expect(store.chats[0].messages.isEmpty)
        #expect(engine.starts.isEmpty)
    }

    /// Admits an encoded body exactly at the 10 MiB limit and starts the normal operation path.
    @Test func testSendAcceptsEncodedBodyAtLimit() throws {
        var settings = AppSettings.initial
        settings.providers = [provider()]
        let builder = RecordingRequestBuilder(body: try encodedBody(ofSize: Limits.requestBodyMaxBytes))
        let (store, _, engine) = makeStore(settings: settings, builder: builder)
        let chatID = store.newChat()
        enterText("boundary request", in: store, chatID: chatID)

        #expect(store.send(chatID: chatID) == .started)
        #expect(engine.starts.count == 1)
        #expect(store.chats[0].draft.text.isEmpty)
    }

    /// Confirms successful send retains the draft's attachment payload in the committed user message.
    @Test func testSentUserMessageRetainsAttachments() {
        var settings = AppSettings.initial
        settings.providers = [provider()]
        let (store, _, _) = makeStore(settings: settings)
        let chatID = store.newChat()
        let attachment = Attachment(
            id: UUID(), kind: .text(fileName: "synthetic.txt", text: "synthetic content", truncated: false), reservedBytes: 17
        )
        store.updateDraft(chatID: chatID) { $0.attachments = [attachment] }

        #expect(store.send(chatID: chatID) == .started)
        #expect(store.chats[0].messages.first?.role == .user)
        #expect(store.chats[0].messages.first?.attachments.map(\.fileName) == ["synthetic.txt"])
        #expect(store.chats[0].draft.attachments.isEmpty)
    }

    /// Verifies title allocation, model selection, deletion, and Welcome-state behavior.
    @Test func testAutoNamesAreDeterministicAndDeletionDoesNotReuseNumbers() {
        var settings = AppSettings.initial
        let selectedProvider = provider()
        settings.providers = [selectedProvider]
        let (store, _, _) = makeStore(settings: settings)
        let first = store.newChat()
        let second = store.newChat()
        #expect(store.chats.map(\.title) == ["Chat 1", "Chat 2"])
        #expect(store.chats[0].providerID == selectedProvider.id)
        #expect(store.chats[0].modelID == "model-a")
        store.deleteChat(chatID: second)
        let third = store.newChat()
        #expect(store.chats.last?.title == "Chat 3")
        #expect(store.selectedChatID == third)
        store.deleteChat(chatID: first)
        store.deleteChat(chatID: third)
        #expect(store.chats.isEmpty)
        #expect(store.selectedChatID == nil)
    }

    /// Reserves a manually assigned Chat N number for the rest of the session after its chat is deleted.
    @Test func testManualChatNumberIsNotReusedAfterDeletion() {
        let (store, _, _) = makeStore(settings: .initial)
        let chatID = store.newChat()
        #expect(store.rename(chatID: chatID, name: "Chat 20"))
        store.deleteChat(chatID: chatID)
        _ = store.newChat()
        #expect(store.chats.last?.title == "Chat 21")
    }

    /// Keeps generated names to a short word-boundary prefix and marks omitted prompt text.
    @Test func testGeneratedTitleUsesBriefWordBoundaryPrefix() {
        var settings = AppSettings.initial
        settings.providers = [provider()]
        let (store, _, engine) = makeStore(settings: settings)
        let chatID = store.newChat()
        enterText("Tell me about practical ways to keep generated conversation names concise for the sidebar", in: store, chatID: chatID)

        #expect(store.send(chatID: chatID) == .started)
        engine.replayBegin(handle: engine.starts[0])

        #expect(store.chats[0].title == "Tell me about practical ways…")
    }

    /// Caps an unbroken Unicode prompt at complete grapheme boundaries and preserves explicit names.
    @Test func testGeneratedTitleBoundsUnbrokenUnicodeAndKeepsManualName() {
        var settings = AppSettings.initial
        settings.providers = [provider()]
        let (store, _, engine) = makeStore(settings: settings)
        let chatID = store.newChat()
        enterText(String(repeating: "👩🏽‍💻", count: 50), in: store, chatID: chatID)

        #expect(store.send(chatID: chatID) == .started)
        engine.replayBegin(handle: engine.starts[0])

        #expect(store.chats[0].title.count == 36)
        #expect(store.chats[0].title.hasSuffix("…"))

        let manuallyNamedChatID = store.newChat()
        #expect(store.rename(chatID: manuallyNamedChatID, name: "My manual title"))
        enterText("A much longer request that should not replace the manual chat title", in: store, chatID: manuallyNamedChatID)
        #expect(store.send(chatID: manuallyNamedChatID) == .started)
        engine.replayBegin(handle: engine.starts[1])
        #expect(store.chats.first(where: { $0.id == manuallyNamedChatID })?.title == "My manual title")
    }

    /// Verifies row-selection fallback, blank-name rejection, manual naming, and isolated drafts.
    @Test func testRenameAndDraftIsolation() {
        let (store, _, _) = makeStore(settings: .initial)
        let first = store.newChat()
        let second = store.newChat()
        #expect(!store.rename(chatID: first, name: " \n "))
        #expect(store.rename(chatID: first, name: "  My Chat  "))
        #expect(store.chats[0].title == "  My Chat  ")
        #expect(store.chats[0].manuallyNamed)
        enterText("first draft", in: store, chatID: first)
        enterText("second draft", in: store, chatID: second)
        #expect(store.chats[0].draft.text == "first draft")
        #expect(store.chats[1].draft.text == "second draft")
        store.select(chatID: first)
        store.deleteChat(chatID: first)
        #expect(store.selectedChatID == second)
        store.deleteChat(chatID: second)
        #expect(store.selectedChatID == nil)
    }

    /// Checks empty, missing-selection and request-builder failures leave the composer untouched.
    @Test func testSendValidationAndLocalErrorPreserveDraft() {
        let (unconfigured, _, _) = makeStore(settings: .initial)
        let unconfiguredChat = unconfigured.newChat()
        #expect(unconfigured.send(chatID: unconfiguredChat) == .empty)
        enterText("kept without a selection", in: unconfigured, chatID: unconfiguredChat)
        #expect(unconfigured.send(chatID: unconfiguredChat) == .noSelection)
        #expect(unconfigured.chats[0].draft.text == "kept without a selection")

        var settings = AppSettings.initial
        settings.providers = [provider()]
        let builder = RecordingRequestBuilder()
        builder.failBuilds(true)
        let (store, _, _) = makeStore(settings: settings, builder: builder)
        let chatID = store.newChat()
        enterText("kept after local error", in: store, chatID: chatID)
        if case .localError = store.send(chatID: chatID) {} else { Issue.record("Expected a local request-building error") }
        #expect(store.chats[0].draft.text == "kept after local error")
        #expect(store.chats[0].messages.isEmpty)
        #expect(store.activeOperationCount == 0)
    }

    /// Regression: the sent user turn (typed text plus attachment chips) must be
    /// part of the chat the request builder serializes (provider-api.md step 3).
    @Test func testSendIncludesSentUserTurnInBuilderInput() {
        var settings = AppSettings.initial
        settings.providers = [provider()]
        let builder = RecordingRequestBuilder()
        let (store, _, _) = makeStore(settings: settings, builder: builder)
        let chatID = store.newChat()
        enterText("include me", in: store, chatID: chatID)
        let note = Attachment(id: UUID(), kind: .note(fileName: "big.bin", sizeBytes: 9_999_999), reservedBytes: 9_999_999)
        store.updateDraft(chatID: chatID) { $0.attachments = [note] }
        #expect(store.send(chatID: chatID) == .started)
        #expect(builder.builtChats.count == 1)
        guard let built = builder.builtChats.first, let last = built.messages.last else {
            Issue.record("Builder input must end with the sent user turn")
            return
        }
        #expect(last.role == .user)
        #expect(last.answerText == "include me")
        #expect(last.attachments.count == 1)
    }

    /// Ensures the previous row is selected when deleting the selected final row.
    @Test func testDeletingSelectedLastRowSelectsPreviousRow() {
        let (store, _, _) = makeStore(settings: .initial)
        let first = store.newChat()
        let second = store.newChat()
        let third = store.newChat()
        store.select(chatID: third)
        store.deleteChat(chatID: third)
        #expect(store.selectedChatID == second)
        #expect(store.chats.map(\.id) == [first, second])
    }

    /// Confirms Stop during regeneration keeps the old answer, records a notice, and ignores late candidate fragments.
    @Test func testRegenerationStopKeepsOriginalResult() {
        var settings = AppSettings.initial
        settings.providers = [provider()]
        let (store, _, engine) = makeStore(settings: settings)
        let chatID = store.newChat()
        enterText("question", in: store, chatID: chatID)
        #expect(store.send(chatID: chatID) == .started)
        let first = engine.starts[0]
        engine.replayAppend(handle: first, thought: nil, answer: "original")
        engine.replayFinish(handle: first, outcome: .completed(finishReason: "stop"))
        let originalID = store.chats[0].messages.last!.id
        #expect(store.regenerate(chatID: chatID) == .started)
        let regeneration = engine.starts[1]
        engine.replayAppend(handle: regeneration, thought: nil, answer: "candidate")
        store.stop(chatID: chatID)
        engine.replayAppend(handle: regeneration, thought: nil, answer: "late")
        let old = store.chats[0].messages.last!
        #expect(old.id == originalID)
        #expect(old.answerText == "original")
        #expect(old.error?.message.contains("previous result was kept") == true)
        #expect(engine.cancellations == [chatID])
    }

    /// Verifies session termination clears RAM state and invalidates every late callback.
    @Test func testEndSessionCancelsAndInvalidatesCallbacks() {
        var settings = AppSettings.initial
        settings.providers = [provider()]
        let (store, _, engine) = makeStore(settings: settings)
        let chatID = store.newChat()
        enterText("session-only", in: store, chatID: chatID)
        #expect(store.send(chatID: chatID) == .started)
        let handle = engine.starts[0]
        store.endSession()
        engine.replayBegin(handle: handle)
        engine.replayAppend(handle: handle, thought: nil, answer: "late")
        engine.replayFinish(handle: handle, outcome: .completed(finishReason: "stop"))
        #expect(store.chats.isEmpty)
        #expect(store.selectedChatID == nil)
        #expect(store.activeOperations.isEmpty)
        #expect(engine.cancellations == [chatID])
        if case .localError = store.send(chatID: chatID) {} else { Issue.record("Expected an ended-session local error") }
    }

    /// Confirms four active chats run concurrently while the fifth submission is queued without starting.
    @Test func testGlobalConcurrencyCapQueuesFifthRequest() {
        var settings = AppSettings.initial
        settings.providers = [provider()]
        let (store, _, _) = makeStore(settings: settings)
        let ids = (0..<5).map { _ in store.newChat() }
        for id in ids { enterText("request", in: store, chatID: id) }
        for id in ids.prefix(Limits.maxConcurrentOperations) { #expect(store.send(chatID: id) == .started) }
        #expect(store.activeOperationCount == 4)
        #expect(store.send(chatID: ids[4]) == .queued)
        #expect(store.chats[4].draft.text.isEmpty)
        #expect(store.chats[4].messages.count == 1)
        #expect(store.chats[4].messages[0].state == .queued)
        #expect(!store.activeOperations.keys.contains(ids[4]))
    }

    /// Ensures Stop invalidates the operation before cancellation and keeps only already-streamed partial text.
    @Test func testStopInvalidatesLateFragmentsAndFinish() {
        var settings = AppSettings.initial
        settings.providers = [provider()]
        let (store, _, engine) = makeStore(settings: settings)
        let chatID = store.newChat()
        enterText("hello", in: store, chatID: chatID)
        #expect(store.send(chatID: chatID) == .started)
        let handle = engine.starts[0]
        engine.replayAppend(handle: handle, thought: "considering", answer: "partial")
        store.stop(chatID: chatID)
        engine.replayAppend(handle: handle, thought: "late", answer: " mutation")
        engine.replayFinish(handle: handle, outcome: .completed(finishReason: "stop"))
        let assistant = store.chats[0].messages[1]
        #expect(assistant.answerText == "partial")
        #expect(assistant.thoughtText == "considering")
        #expect(hasState(assistant, .stopped))
        #expect(store.activeOperationCount == 0)
        #expect(engine.cancellations == [chatID])
    }

    /// Ensures alternating SSE thought/answer fragments remain one part per channel instead of one part per delta.
    @Test func testAlternatingStreamingFragmentsCoalesceByChannel() {
        var settings = AppSettings.initial
        settings.providers = [provider()]
        let (store, _, engine) = makeStore(settings: settings)
        let chatID = store.newChat()
        enterText("question", in: store, chatID: chatID)
        #expect(store.send(chatID: chatID) == .started)
        let handle = engine.starts[0]
        engine.replayAppend(handle: handle, thought: "thought-1", answer: "answer-1")
        engine.replayAppend(handle: handle, thought: "thought-2", answer: "answer-2")
        engine.replayFinish(handle: handle, outcome: .completed(finishReason: "stop"))
        let assistant = store.chats[0].messages.last!
        #expect(assistant.thoughtText == "thought-1thought-2")
        #expect(assistant.answerText == "answer-1answer-2")
        #expect(assistant.parts.count == 2)
    }

    /// Verifies Retry reuses the same request snapshot/token and never duplicates the user turn.
    @Test func testRetryReusesSnapshotWithoutAddingUserMessage() {
        var settings = AppSettings.initial
        settings.providers = [provider()]
        let (store, _, engine) = makeStore(settings: settings)
        let chatID = store.newChat()
        enterText("one user turn", in: store, chatID: chatID)
        #expect(store.send(chatID: chatID) == .started)
        let firstHandle = engine.starts[0]
        engine.replayFinish(handle: firstHandle, outcome: .failed(ErrorNotice(message: "failed", kind: .transport("test"))))
        let firstAssistant = store.chats[0].messages.last!
        #expect(hasState(firstAssistant, .failed))
        #expect(store.retry(chatID: chatID) == .started)
        let retryHandle = engine.starts[1]
        #expect(retryHandle.snapshot.id == firstHandle.snapshot.id)
        #expect(retryHandle.opToken == firstHandle.opToken)
        #expect(retryHandle.generation != firstHandle.generation)
        #expect(store.chats[0].messages.filter { $0.role == .user }.count == 1)
        #expect(store.chats[0].messages.last?.state.isSending == true)
        engine.replayFinish(handle: firstHandle, outcome: .completed(finishReason: "stop"))
        #expect(store.activeOperations[chatID]?.generation == retryHandle.generation)
    }

    /// Confirms callbacks delivered after deletion cannot recreate a removed chat or message.
    @Test func testCallbacksAfterDeletionAreIgnored() {
        var settings = AppSettings.initial
        settings.providers = [provider()]
        let (store, _, engine) = makeStore(settings: settings)
        let chatID = store.newChat()
        enterText("temporary", in: store, chatID: chatID)
        #expect(store.send(chatID: chatID) == .started)
        let handle = engine.starts[0]
        store.deleteChat(chatID: chatID)
        engine.replayAppend(handle: handle, thought: nil, answer: "late")
        engine.replayFinish(handle: handle, outcome: .failed(ErrorNotice(message: "late", kind: .transport("test"))))
        #expect(store.chats.isEmpty)
        #expect(store.activeOperations.isEmpty)
        #expect(engine.cancellations == [chatID])
    }

    /// Tests bounded Unicode naming, normalized whitespace, attachment-only naming, and manual-name locking.
    @Test func testAutoNamingUnicodeAttachmentsAndManualLock() {
        var settings = AppSettings.initial
        settings.providers = [provider()]
        let (store, _, engine) = makeStore(settings: settings)
        let unicodeChat = store.newChat()
        enterText("  \(String(repeating: "Ж", count: 52))\n tail  ", in: store, chatID: unicodeChat)
        #expect(store.send(chatID: unicodeChat) == .started)
        engine.replayBegin(handle: engine.starts[0])
        let firstAutomaticName = String(repeating: "Ж", count: 35) + "…"
        #expect(store.chats[0].title == firstAutomaticName)
        engine.replayFinish(handle: engine.starts[0], outcome: .completed(finishReason: "stop"))
        enterText("a later user turn", in: store, chatID: unicodeChat)
        #expect(store.send(chatID: unicodeChat) == .started)
        engine.replayBegin(handle: engine.starts[1])
        #expect(store.chats[0].title == firstAutomaticName)
        engine.replayFinish(handle: engine.starts[1], outcome: .completed(finishReason: "stop"))

        let attachmentChat = store.newChat()
        let image = Attachment(id: UUID(), kind: .image(fileName: "synthetic.png", bytes: Data([1]), mime: "image/png"), reservedBytes: 1)
        store.updateDraft(chatID: attachmentChat) { $0.attachments = [image] }
        #expect(store.send(chatID: attachmentChat) == .started)
        engine.replayBegin(handle: engine.starts[2])
        #expect(store.chats[1].title == "Attachments")

        let renamedChat = store.newChat()
        #expect(store.rename(chatID: renamedChat, name: "Pinned"))
        enterText("not an auto-name", in: store, chatID: renamedChat)
        #expect(store.send(chatID: renamedChat) == .started)
        engine.replayBegin(handle: engine.starts[3])
        #expect(store.chats[2].title == "Pinned")
    }

    /// Verifies successful regeneration builds without the old result and replaces it atomically.
    @Test func testRegenerationSuccessReplacesOldPartsAtomically() {
        var settings = AppSettings.initial
        settings.providers = [provider()]
        let (store, builder, engine) = makeStore(settings: settings)
        let chatID = store.newChat()
        enterText("question", in: store, chatID: chatID)
        #expect(store.send(chatID: chatID) == .started)
        let first = engine.starts[0]
        engine.replayAppend(handle: first, thought: "old thought", answer: "old answer")
        engine.replayFinish(handle: first, outcome: .completed(finishReason: "stop"))
        let oldAssistant = store.chats[0].messages.last!
        let userCount = store.chats[0].messages.filter { $0.role == .user }.count
        #expect(store.regenerate(chatID: chatID) == .started)
        let regeneration = engine.starts[1]
        #expect(builder.builtChats.last?.messages.contains(where: { $0.id == oldAssistant.id }) == false)
        #expect(store.chats[0].messages.filter { $0.role == .user }.count == userCount)
        engine.replayAppend(handle: regeneration, thought: "new thought", answer: "new answer")
        engine.replayFinish(handle: regeneration, outcome: .completed(finishReason: "stop"))
        let replacement = store.chats[0].messages.last!
        #expect(replacement.id != oldAssistant.id)
        #expect(replacement.thoughtText == "new thought")
        #expect(replacement.answerText == "new answer")
        #expect(replacement.error == nil)
        #expect(store.chats[0].messages.filter { $0.role == .assistant }.count == 1)
    }

    /// Verifies a failed regeneration candidate is discarded while the prior result receives the attempt notice.
    @Test func testRegenerationFailureKeepsOldResultAndDiscardsCandidate() {
        var settings = AppSettings.initial
        settings.providers = [provider()]
        let (store, _, engine) = makeStore(settings: settings)
        let chatID = store.newChat()
        enterText("question", in: store, chatID: chatID)
        #expect(store.send(chatID: chatID) == .started)
        let first = engine.starts[0]
        engine.replayAppend(handle: first, thought: "original thought", answer: "original answer")
        engine.replayFinish(handle: first, outcome: .completed(finishReason: "stop"))
        let oldAssistantID = store.chats[0].messages.last!.id
        #expect(store.regenerate(chatID: chatID) == .started)
        let regeneration = engine.starts[1]
        engine.replayAppend(handle: regeneration, thought: nil, answer: "uncommitted")
        engine.replayFinish(handle: regeneration, outcome: .failed(ErrorNotice(message: "safe failure", kind: .transport("test"))))
        let preserved = store.chats[0].messages.last!
        #expect(preserved.id == oldAssistantID)
        #expect(preserved.answerText == "original answer")
        #expect(preserved.thoughtText == "original thought")
        #expect(preserved.error?.message == "safe failure")
        engine.replayAppend(handle: regeneration, thought: nil, answer: "late")
        #expect(store.chats[0].messages.last?.answerText == "original answer")
    }

    /// Confirms changing selection affects future sends but not an active request snapshot.
    @Test func testSelectionChangeDoesNotMutateInflightSnapshot() {
        var settings = AppSettings.initial
        let firstProvider = provider(models: ["model-a"])
        let secondProvider = provider(models: ["model-b"])
        settings.providers = [firstProvider, secondProvider]
        let (store, _, engine) = makeStore(settings: settings)
        let chatID = store.newChat()
        enterText("first", in: store, chatID: chatID)
        #expect(store.send(chatID: chatID) == .started)
        let originalSnapshot = engine.starts[0].snapshot
        store.setSelection(chatID: chatID, providerID: secondProvider.id, modelID: "model-b")
        #expect(engine.starts[0].snapshot.providerID == firstProvider.id)
        #expect(engine.starts[0].snapshot.modelID == "model-a")
        #expect(store.chats[0].providerID == secondProvider.id)
        #expect(store.chats[0].modelID == "model-b")
        #expect(originalSnapshot.id == engine.starts[0].snapshot.id)
    }

    /// Tests replacement provider mapping, same-model retention, supported-model fallback, and explicit disconnection.
    @Test func testProviderDeletionReplacementAndDisconnectChoices() {
        let deletedA = provider(models: ["shared"])
        let deletedB = provider(models: ["missing-model"])
        let deletedC = provider(models: ["old"])
        let replacementKeep = provider(models: ["shared", "fallback"])
        let replacementFallback = provider(models: ["fallback"])
        let replacementEmpty = provider(models: [])
        var settings = AppSettings.initial
        settings.providers = [deletedA, deletedB, deletedC, replacementKeep, replacementFallback, replacementEmpty]
        let builder = RecordingRequestBuilder()
        let engine = MockOperationEngine()
        let store = ChatsStore(requestBuilding: builder, settingsProvider: { settings }, engine: engine)
        let keepChat = store.newChat()
        let fallbackChat = store.newChat()
        let disconnectedChat = store.newChat()
        store.setSelection(chatID: keepChat, providerID: deletedA.id, modelID: "shared")
        store.setSelection(chatID: fallbackChat, providerID: deletedB.id, modelID: "missing-model")
        store.setSelection(chatID: disconnectedChat, providerID: deletedC.id, modelID: "old")
        settings.providers = [replacementKeep, replacementFallback, replacementEmpty]
        store.applyProviderDeletions(
            replacedBy: [deletedA.id: replacementKeep.id, deletedB.id: replacementFallback.id, deletedC.id: replacementEmpty.id],
            disconnected: [deletedC.id]
        )
        #expect(store.chats[0].providerID == replacementKeep.id)
        #expect(store.chats[0].modelID == "shared")
        #expect(store.chats[1].providerID == replacementFallback.id)
        #expect(store.chats[1].modelID == "fallback")
        #expect(store.chats[2].providerID == nil)
        #expect(store.chats[2].modelID == nil)
        #expect(!chatSelectionValid(store.chats[2], in: settings))
    }
    /// Original regeneration preserves payload and refuses silent provider rerouting or edited settings.
    @Test func testReplayUsesSnapshotAndRequiresExplicitCurrentSettings() {
        var settings = AppSettings.initial
        settings.providers = [provider()]
        let engine = MockOperationEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
        let id = store.newChat()
        enterText("original question", in: store, chatID: id)
        #expect(store.send(chatID: id) == .started)
        let original = engine.starts[0]
        engine.replayAppend(handle: original, thought: nil, answer: "old answer")
        engine.replayFinish(handle: original, outcome: .completed(finishReason: "stop"))
        #expect(store.regenerate(chatID: id) == .started)
        let replay = engine.starts[1]
        #expect(replay.snapshot.body == original.snapshot.body)
        #expect(replay.snapshot.opToken != original.snapshot.opToken)
        engine.replayFinish(handle: replay, outcome: .failed(ErrorNotice(message: "failure", kind: .transport("synthetic"))))
        settings.providers[0].baseURL = "https://edited.invalid/v1"
        guard case .localError = store.regenerate(chatID: id) else { Issue.record("Edited provider replay must fail locally"); return }
        #expect(store.regenerate(chatID: id, useCurrentSettings: true) == .started)
        let changed = engine.starts[2]
        #expect(changed.snapshot.baseURL.host == "edited.invalid")
        engine.replayFinish(handle: changed, outcome: .failed(ErrorNotice(message: "failure", kind: .transport("synthetic"))))
        guard case .localError = store.retry(chatID: id) else { Issue.record("Retry must reject edited original settings"); return }
        settings.providers = []
        guard case .localError = store.regenerate(chatID: id) else { Issue.record("Deleted provider must not reroute"); return }
    }

    /// Large manually assigned numeric titles cannot overflow the next automatic title.
    @Test func testNumericTitleDoesNotOverflow() {
        let (store, _, _) = makeStore(settings: .initial)
        let first = store.newChat()
        #expect(store.rename(chatID: first, name: "Chat 99999999999999999999"))
        _ = store.newChat()
        #expect(store.chats.last?.title == "Chat 100000000000000000000")
    }

    /// Legacy unsupported capability overrides cannot prevent selecting a configured model or starting its request.
    @Test func testCapabilityMetadataDoesNotBlockSelectionAndRequests() throws {
        var configured = provider()
        configured.models[0].chat = .unsupported
        var overrides = ModelOverride.empty
        overrides.capabilities = .init(chat: .unsupported, vision: .unsupported)
        configured.modelOverrides["model-a"] = overrides
        var settings = AppSettings.initial
        settings.providers = [configured]
        #expect(firstChatSelection(in: settings)?.modelID == "model-a")
        #expect(chatEligibleModels(in: configured).count == 1)
        let engine = MockOperationEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
        let id = store.newChat()
        enterText("question", in: store, chatID: id)
        #expect(store.send(chatID: id) == .started)
    }

}

/// Deterministic request builder that records copied input chats, returns a canned body, and can throw a local failure.
private final class RecordingRequestBuilder: RequestBuilding, @unchecked Sendable {
    private let lock = NSLock()
    private let body: [String: JSONValue]
    private var shouldFail = false
    private var recordedChats: [Chat] = []

    /// Creates a builder that returns the supplied synthetic request body.
    init(body: [String: JSONValue] = [:]) { self.body = body }

    /// Sets whether the next and subsequent synthetic request builds fail.
    func failBuilds(_ fail: Bool) { lock.withLock { shouldFail = fail } }

    /// Returns the request inputs already observed by the builder.
    var builtChats: [Chat] { lock.withLock { recordedChats } }

    /// Records a chat and returns a stable-shape synthetic snapshot or the configured local error.
    func buildChatRequest(chat: Chat, provider: ProviderConfig, settings: AppSettings) throws -> RequestSnapshot {
        let fails = lock.withLock { () -> Bool in
            recordedChats.append(chat)
            return shouldFail
        }
        if fails { throw BuilderFailure.synthetic }
        return RequestSnapshot(
            id: UUID(), chatID: chat.id, opToken: UUID(), providerID: provider.id,
            modelID: chat.modelID ?? provider.models.first?.id ?? "model-a",
            baseURL: URL(string: "https://example.test/v1")!, operationPath: "chat/completions",
            headers: [:], body: body, thoughtProfile: .default,
            timeouts: .init(firstByte: 30, idle: 60, total: 300), createdAt: Date(timeIntervalSince1970: 1)
        )
    }

    /// Builds the shape required by the injected protocol; image behavior is outside these store tests.
    func buildImageRequest(chatID: UUID, prompt: String, size: String?, imageProvider: ImageProviderConfig, settings: AppSettings) throws -> RequestSnapshot {
        RequestSnapshot(
            id: UUID(), chatID: chatID, opToken: UUID(), providerID: imageProvider.id,
            modelID: imageProvider.modelID, baseURL: URL(string: "https://example.test/v1")!,
            operationPath: imageProvider.imagePath, headers: [:], body: [:], thoughtProfile: .default,
            timeouts: .init(firstByte: 30, idle: 60, total: 600), createdAt: Date(timeIntervalSince1970: 1)
        )
    }
}

/// Local request-building failure used to keep store tests independent of provider/network state.
private enum BuilderFailure: Error { case synthetic }

/// MainActor mock engine that records handles and replays observer events on demand.
@MainActor
private final class MockOperationEngine: OperationEngine {
    private(set) var starts: [OperationHandle] = []
    private(set) var cancellations: [UUID] = []
    private var observer: (any OperationObserver)?

    /// Captures a handle/observer pair without executing or networking.
    func start(handle: OperationHandle, observer: any OperationObserver) {
        starts.append(handle)
        self.observer = observer
    }

    /// Records cancellation of one chat operation.
    func cancel(chatID: UUID) { cancellations.append(chatID) }

    /// Replays the provider-accepted callback for a previously recorded handle.
    func replayBegin(handle: OperationHandle) { observer?.didBeginStreaming(handle: handle) }

    /// Replays streaming fragments, including deliberately late fragments.
    func replayAppend(handle: OperationHandle, thought: String?, answer: String?) {
        observer?.didAppend(handle: handle, thought: thought, answer: answer)
    }

    /// Replays one terminal outcome, including deliberately late terminal callbacks.
    func replayFinish(handle: OperationHandle, outcome: OperationOutcome) {
        observer?.didFinish(handle: handle, outcome: outcome)
    }
}

/// A tiny pattern helper used by one retry assertion without changing production enum conformance.
private extension MessageState {
    var isSending: Bool { if case .sending = self { true } else { false } }
}
