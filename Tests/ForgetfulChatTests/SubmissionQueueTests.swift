// SubmissionQueueTests.swift — observable FIFO admissions, cancellation and captured-setting boundaries for RAM-only queued submissions.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat

/// Exercises the production store and serializer while synthetic callbacks control when provider work can advance.
@MainActor
struct SubmissionQueueTests {
    /// A spoken queued turn preserves the independently edited composer and uses its admitted assistant identity.
    @Test func voiceReceiptPreservesComposerThroughQueueExecution() throws {
        let engine = SubmissionQueueEngine()
        let store = makeStore(engine: engine)
        let id = store.newChat()
        #expect(send("Blocking turn", in: store, chatID: id) == .started)
        let blocker = try #require(engine.starts.last)
        store.updateDraft(chatID: id) { $0.text = "Unsent typed draft" }
        let receipt = store.submitText(chatID: id, text: "/imagine stays recognized text")
        #expect(receipt.result == .queued)
        #expect(store.chats[0].draft.text == "Unsent typed draft")
        let assistantID = try #require(receipt.assistantMessageID)
        finishText("Completed blocker", handle: blocker, store: store)
        #expect(engine.starts.last?.targetMessageID == assistantID)
        #expect(engine.starts.last?.kind == .chat)
        #expect(store.chats[0].draft.text == "Unsent typed draft")
        #expect(store.chats[0].messages.contains { $0.id == receipt.userMessageID })
    }

    /// An image follow-up queued during story writing sees the completed story and keeps its two-image batch ahead of later work.
    @Test func queuedStoryFollowupUsesCompletedContextAndSerialBatch() throws {
        let engine = SubmissionQueueEngine()
        let store = makeStore(engine: engine)
        let id = store.newChat()
        #expect(send("write a story about a butterfly", in: store, chatID: id) == .started)
        let story = try #require(engine.starts.last)
        #expect(send("make 2 images", in: store, chatID: id) == .queued)
        let queued = try #require(store.chats[0].messages.first { $0.state == .queued })
        #expect(queued.answerText == "make 2 images")
        #expect(queued.operationKind == .chat)
        store.updateDraft(chatID: id) { $0.text = "New unsent draft" }
        finishText("A blue butterfly found a warm home beneath an oak leaf.", handle: story, store: store)
        #expect(engine.starts.count == 2)
        let preparation = try #require(engine.starts.last)
        #expect(preparation.kind == .chat)
        let preparationBody = try body(preparation.snapshot)
        #expect(preparationBody.contains("A blue butterfly found a warm home"))
        #expect(preparationBody.contains("write a story about a butterfly"))
        #expect(!preparationBody.contains("PRIVATE_QUEUE_THOUGHT"))
        #expect(store.chats[0].draft.text == "New unsent draft")
        #expect(store.chats[0].messages.filter { $0.role == .user && $0.answerText == "make 2 images" }.count == 1)
        #expect(store.chats[0].messages.contains { $0.id == queued.id && $0.state == .completed })
        try finishImageToolPlan(Array(repeating: "A blue butterfly beneath an oak leaf, warm storybook illustration.", count: 2), handle: preparation, store: store)
        let image1 = try #require(engine.starts.last)
        #expect(image1.kind == .image)
        #expect(send("Explain the ending", in: store, chatID: id) == .queued)
        store.didFinish(handle: image1, outcome: .completedImage(try png()))
        let image2 = try #require(engine.starts.last)
        #expect(image2.kind == .image)
        #expect(image2.snapshot.body["prompt"] == image1.snapshot.body["prompt"])
        #expect(image2.snapshot.body["seed"] != image1.snapshot.body["seed"])
        store.didFinish(handle: image2, outcome: .completedImage(try png()))
        #expect(engine.starts.count == 5)
        #expect(engine.starts.last?.kind == .chat)
        let last = try #require(engine.starts.last)
        #expect(try body(last.snapshot).contains("Explain the ending"))
    }

    /// Cancel removes only the pending middle request; future queued turns never leak into an earlier request body.
    @Test func cancellingQueuedTurnPreservesFIFOAndVisibleIdentity() throws {
        let engine = SubmissionQueueEngine()
        let store = makeStore(engine: engine)
        let id = store.newChat()
        #expect(send("First request", in: store, chatID: id) == .started)
        let first = try #require(engine.starts.last)
        #expect(send("Second request", in: store, chatID: id) == .queued)
        #expect(send("CANCEL_THIS_REQUEST", in: store, chatID: id) == .queued)
        #expect(send("FUTURE_FOURTH_REQUEST", in: store, chatID: id) == .queued)
        let canceled = try #require(store.chats[0].messages.first { $0.answerText == "CANCEL_THIS_REQUEST" })
        #expect(store.cancelQueuedMessage(chatID: id, messageID: canceled.id))
        #expect(!store.cancelQueuedMessage(chatID: id, messageID: first.targetMessageID))
        #expect(!store.chats[0].messages.contains { $0.id == canceled.id })
        finishText("First answer", handle: first, store: store)
        let second = try #require(engine.starts.last)
        let secondBody = try body(second.snapshot)
        #expect(secondBody.contains("Second request"))
        #expect(!secondBody.contains("CANCEL_THIS_REQUEST"))
        #expect(!secondBody.contains("FUTURE_FOURTH_REQUEST"))
        finishText("Second answer", handle: second, store: store)
        let fourth = try #require(engine.starts.last)
        #expect(try body(fourth.snapshot).contains("FUTURE_FOURTH_REQUEST"))
        #expect(engine.starts.count == 3)
        #expect(store.chats[0].messages.filter { $0.role == .user && $0.answerText == "Second request" }.count == 1)
        #expect(store.chats[0].messages.filter { $0.state == .queued }.isEmpty)
    }

    /// Settings edited after enqueue cannot silently reroute the pending request or overwrite the current composer/selection.
    @Test func queuedRequestKeepsCapturedProviderSettings() throws {
        let settings = SubmissionQueueSettings()
        var secondProvider = LocalProviderPresets.chat
        secondProvider.id = UUID()
        secondProvider.name = "Another synthetic provider"
        secondProvider.baseURL = "https://other.example.invalid/v1"
        settings.value.providers.append(secondProvider)
        let engine = SubmissionQueueEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings.value }, engine: engine)
        let id = store.newChat()
        #expect(send("Blocking request", in: store, chatID: id) == .started)
        let blocker = try #require(engine.starts.last)
        #expect(send("Captured destination request", in: store, chatID: id) == .queued)
        let queued = try #require(store.chats[0].messages.last { $0.state == .queued })
        #expect(queued.requestSnapshot?.providerID == LocalProviderPresets.chatID)
        settings.value.providers[0].baseURL = "https://edited.example.invalid/v1"
        settings.value.globalSystemPrompt = "UNSAVED_LATER_SETTING"
        store.setSelection(chatID: id, providerID: secondProvider.id, modelID: secondProvider.selectedModelID)
        store.updateDraft(chatID: id) { $0.text = "Current unsent text" }
        finishText("Finished blocker", handle: blocker, store: store)
        let captured = try #require(engine.starts.last)
        #expect(captured.snapshot.providerID == LocalProviderPresets.chatID)
        #expect(captured.snapshot.baseURL.absoluteString == LocalProviderPresets.chat.baseURL)
        let capturedBody = try body(captured.snapshot)
        #expect(!capturedBody.contains("UNSAVED_LATER_SETTING"))
        #expect(store.chats[0].providerID == secondProvider.id)
        #expect(store.chats[0].draft.text == "Current unsent text")
    }

    /// The fifth chat waits for a real global slot and begins as soon as an earlier terminal frees one.
    @Test func queuedChatWaitsForGlobalExecutionSlot() throws {
        let engine = SubmissionQueueEngine()
        let store = makeStore(engine: engine)
        for index in 0..<Limits.maxConcurrentOperations {
            let id = store.newChat()
            #expect(send("Active chat \(index)", in: store, chatID: id) == .started)
        }
        let waiting = store.newChat()
        #expect(send("Waiting for a slot", in: store, chatID: waiting) == .queued)
        #expect(engine.starts.count == Limits.maxConcurrentOperations)
        let first = try #require(engine.starts.first)
        finishText("Freed slot", handle: first, store: store)
        #expect(engine.starts.count == Limits.maxConcurrentOperations + 1)
        #expect(engine.starts.last?.chatID == waiting)
        #expect(store.activeOperations.count == Limits.maxConcurrentOperations)
    }

    /// Direct image actions queue without consuming the composer and resume as image calls, not chat calls.
    @Test func imageActionQueuesDuringImageGeneration() throws {
        let engine = SubmissionQueueEngine()
        let store = makeStore(engine: engine)
        let id = store.newChat()
        #expect(store.generateImage(chatID: id, prompt: "First synthetic image") == .started)
        let first = try #require(engine.starts.last)
        store.updateDraft(chatID: id) { $0.text = "Keep this unsent text" }
        #expect(store.generateImage(chatID: id, prompt: "Second synthetic image") == .queued)
        let queued = try #require(store.chats[0].messages.last { $0.state == .queued })
        #expect(queued.operationKind == .image)
        #expect(queued.generatedImagePrompt == "Second synthetic image")
        #expect(store.chats[0].draft.text == "Keep this unsent text")
        store.didFinish(handle: first, outcome: .completedImage(try png()))
        #expect(engine.starts.count == 2)
        #expect(engine.starts.last?.kind == .image)
        #expect(engine.starts.last?.snapshot.body["prompt"] == .string("Second synthetic image"))
        #expect(store.chats[0].draft.text == "Keep this unsent text")
    }

    /// Stop waits for cancellation acknowledgement before dispatching; stale old callbacks cannot duplicate the next task.
    @Test func stopResumesQueueOnlyAfterTerminalAcknowledgement() throws {
        let engine = SubmissionQueueEngine()
        let store = makeStore(engine: engine)
        let id = store.newChat()
        #expect(send("Active request", in: store, chatID: id) == .started)
        let active = try #require(engine.starts.last)
        #expect(send("Queued successor", in: store, chatID: id) == .queued)
        store.stop(chatID: id)
        #expect(engine.starts.count == 1)
        #expect(store.activeOperations.isEmpty)
        store.didFinish(handle: active, outcome: .stopped)
        #expect(engine.starts.count == 2)
        let successor = try #require(engine.starts.last)
        #expect(try body(successor.snapshot).contains("Queued successor"))
        store.didFinish(handle: active, outcome: .completed(finishReason: "stop"))
        #expect(engine.starts.count == 2)
        #expect(store.activeOperations[id]?.opToken == successor.opToken)
    }

    /// Reset, deletion and session end remove unstarted submissions before cancellation callbacks can revive them.
    @Test func destructiveSessionActionsDropQueuedWork() throws {
        for action in ["reset", "delete", "end"] {
            let engine = SubmissionQueueEngine()
            let store = makeStore(engine: engine)
            let id = store.newChat()
            #expect(send("Active request", in: store, chatID: id) == .started)
            let active = try #require(engine.starts.last)
            #expect(send("Never execute this queued request", in: store, chatID: id) == .queued)
            switch action {
            case "reset": #expect(store.resetChat(chatID: id))
            case "delete": store.deleteChat(chatID: id)
            default: store.endSession()
            }
            store.didFinish(handle: active, outcome: .stopped)
            #expect(engine.starts.count == 1)
            #expect(store.chats.flatMap(\.messages).allSatisfy { $0.state != .queued })
        }
    }

    /// The bounded queue refuses excess work locally without losing the rejected draft or changing active network work.
    @Test func fullQueuePreservesRejectedDraft() throws {
        let engine = SubmissionQueueEngine()
        let store = makeStore(engine: engine)
        let id = store.newChat()
        #expect(send("Active request", in: store, chatID: id) == .started)
        for index in 0..<ChatsStore.maximumQueuedSubmissions {
            #expect(send("Queued request \(index)", in: store, chatID: id) == .queued)
        }
        let text = "This request should remain in the composer"
        guard case .localError = send(text, in: store, chatID: id) else {
            Issue.record("An overfull queue must reject the new submission")
            return
        }
        #expect(store.chats[0].draft.text == text)
        #expect(store.chats[0].messages.filter { $0.state == .queued }.count == ChatsStore.maximumQueuedSubmissions)
        #expect(engine.starts.count == 1)
    }

    /// Creates a credential-free session using the production request builder with a manually driven engine.
    private func makeStore(engine: SubmissionQueueEngine) -> ChatsStore {
        var settings = LocalProviderPresets.settings
        settings.defaultImageProviderID = LocalProviderPresets.imageID
        return ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
    }

    /// Enters and submits text through the same store interface used by the native composer.
    private func send(_ text: String, in store: ChatsStore, chatID: UUID) -> SendResult {
        store.updateDraft(chatID: chatID) { $0.text = text }
        return store.send(chatID: chatID)
    }

    /// Completes one text response with a distinct synthetic thought to test disclosure boundaries.
    private func finishText(_ answer: String, handle: OperationHandle, store: ChatsStore) {
        store.didAppend(handle: handle, thought: "PRIVATE_QUEUE_THOUGHT", answer: answer)
        store.didFinish(handle: handle, outcome: .completed(finishReason: "stop"))
    }

    /// Encodes captured parameters for contract assertions without contacting any endpoint.
    private func body(_ snapshot: RequestSnapshot) throws -> String {
        String(decoding: try RequestBuilder().encode(snapshot.body), as: UTF8.self)
    }

    /// Supplies one valid tiny PNG entirely in RAM for image terminal callbacks.
    private func png() throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        for y in 0..<2 { for x in 0..<2 { bitmap.setColor(.blue, atX: x, y: y) } }
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }
}

/// Mutable isolated settings show that queue inputs cannot be rerouted by later editor changes.
@MainActor private final class SubmissionQueueSettings {
    var value = LocalProviderPresets.settings
}

/// Captures admitted operations while tests explicitly deliver terminal outcomes and cancellation acknowledgements.
@MainActor private final class SubmissionQueueEngine: OperationEngine {
    private(set) var starts: [OperationHandle] = []
    /// Records the immutable snapshot without executing provider or filesystem work.
    func start(handle: OperationHandle, observer: any OperationObserver) { starts.append(handle) }
    /// Leaves acknowledgement timing under the test's explicit terminal callback control.
    func cancel(chatID: UUID) {}
}
