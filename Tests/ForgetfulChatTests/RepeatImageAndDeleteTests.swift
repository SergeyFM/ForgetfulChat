// RepeatImageAndDeleteTests.swift — exact prompt reuse, cancellation-safe message deletion and output-limit completion.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat

/// Exercises real store snapshots and shared-budget transitions using only synthetic in-memory completions.
@MainActor
struct RepeatImageAndDeleteTests {
    /// “One more” is interpreted through the same model tool and reuses the exact completed image prompt with a fresh seed.
    @Test func anotherImageUsesCapturedExactPrompt() throws {
        let engine = RepeatDeleteEngine()
        let store = makeStore(engine)
        let id = store.newChat()
        let original = "A blue butterfly in a forest; preserve exact punctuation — café."
        #expect(store.generateImage(chatID: id, prompt: original) == .started)
        let image = try #require(engine.starts.last)
        store.didFinish(handle: image, outcome: .completedImage(try png()))
        store.updateDraft(chatID: id) { $0.text = "one more" }
        #expect(store.send(chatID: id) == .started)
        let interpretation = try #require(engine.starts.last)
        #expect(interpretation.kind == .chat)
        let body = String(decoding: try RequestBuilder().encode(interpretation.snapshot.body), as: UTF8.self)
        #expect(body.contains("Previous generated image metadata"))
        store.didReceiveImageToolCall(handle: interpretation, arguments: "{\"mode\":\"repeat_previous\",\"images\":[],\"count\":1}")
        store.didFinish(handle: interpretation, outcome: .completed(finishReason: "tool_calls"))
        let repeatImage = try #require(engine.starts.last)
        #expect(repeatImage.kind == .image)
        #expect(repeatImage.snapshot.body["prompt"] == .string(original))
        #expect(repeatImage.snapshot.body["seed"] != image.snapshot.body["seed"])
        #expect(repeatImage.snapshot.providerID == image.snapshot.providerID)
    }

    /// A follow-up queued before the first image finishes resolves that image as its repeat source when it starts.
    @Test func queuedRepeatUsesJustCompletedImageAndCanRepeatThree() throws {
        let engine = RepeatDeleteEngine()
        let store = makeStore(engine)
        let id = store.newChat()
        #expect(store.generateImage(chatID: id, prompt: "Exact queued-repeat prompt") == .started)
        let first = try #require(engine.starts.last)
        store.updateDraft(chatID: id) { $0.text = "three more" }
        #expect(store.send(chatID: id) == .queued)
        store.didFinish(handle: first, outcome: .completedImage(try png()))
        let decision = try #require(engine.starts.last)
        #expect(decision.kind == .chat)
        store.didReceiveImageToolCall(handle: decision, arguments: "{\"mode\":\"repeat_previous\",\"images\":[],\"count\":3}")
        store.didFinish(handle: decision, outcome: .completed(finishReason: "tool_calls"))
        var seeds:Set<Double> = []
        for _ in 0..<3 {
            let image = try #require(engine.starts.last)
            #expect(image.kind == .image)
            #expect(image.snapshot.body["prompt"] == .string("Exact queued-repeat prompt"))
            guard case .number(let seed) = image.snapshot.body["seed"] else { Issue.record("Missing seed"); return }
            #expect(seeds.insert(seed).inserted)
            store.didFinish(handle: image, outcome: .completedImage(try png()))
        }
        #expect(store.activeOperations.isEmpty)
    }

    /// No image exists to repeat: fail visibly without inventing a prompt, repairing the model or contacting an image provider.
    @Test func repeatWithoutSourceCannotGenerate() throws {
        let engine = RepeatDeleteEngine()
        let store = makeStore(engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "one more" }
        #expect(store.send(chatID: id) == .started)
        let handle = try #require(engine.starts.last)
        store.didReceiveImageToolCall(handle: handle, arguments: "{\"mode\":\"repeat_previous\",\"images\":[]}")
        store.didFinish(handle: handle, outcome: .completed(finishReason: "tool_calls"))
        #expect(engine.starts.count == 1)
        #expect(store.chats[0].messages.last?.error?.message.contains("Generate an image") == true)
    }

    /// Repeat arguments cannot smuggle replacement text, booleans, fractional counts or out-of-range batches.
    @Test func repeatPlanBoundsAndExactSourceContract() throws {
        #expect(try ImageActionPlan.parse("{\"mode\":\"repeat_previous\",\"images\":[]}", nativeTool: true) == .repeatPrevious(1))
        #expect(try ImageActionPlan.parse("{\"action\":\"generate_images\",\"mode\":\"repeat_previous\",\"images\":[],\"count\":99}", nativeTool: false) == .repeatPrevious(99))
        for count in ["0","100","1.5","true","\"2\""] {
            #expect(throws: ImageActionPlanError.self) {
                try ImageActionPlan.parse("{\"mode\":\"repeat_previous\",\"images\":[],\"count\":"+count+"}", nativeTool: true)
            }
        }
        #expect(throws: ImageActionPlanError.self) {
            try ImageActionPlan.parse("{\"mode\":\"repeat_previous\",\"images\":[{\"prompt\":\"Replacement\"}]}", nativeTool: true)
        }
    }

    /// Deleting an active answer cancels its work and late fragments cannot recreate the deleted block.
    @Test func deletingActiveAnswerCancelsBeforeRemoval() throws {
        let engine = RepeatDeleteEngine()
        let store = makeStore(engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Write a story" }
        #expect(store.send(chatID: id) == .started)
        let handle = try #require(engine.starts.last)
        store.didAppend(handle: handle, thought: nil, answer: "Partial answer")
        store.deleteMessage(chatID: id, messageID: handle.targetMessageID)
        #expect(engine.cancelled == [id])
        #expect(!store.chats[0].messages.contains { $0.id == handle.targetMessageID })
        store.didAppend(handle: handle, thought: nil, answer: "Late answer")
        store.didFinish(handle: handle, outcome: .completed(finishReason: "stop"))
        #expect(!store.chats[0].messages.contains { $0.answerText.contains("Late answer") })
    }

    /// Deleting a completed reply removes it from subsequent context while leaving other turns untouched.
    @Test func deletingCompletedReplyRemovesFutureContext() throws {
        let engine = RepeatDeleteEngine()
        let store = makeStore(engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "First question" }
        #expect(store.send(chatID: id) == .started)
        let first = try #require(engine.starts.last)
        store.didAppend(handle: first, thought: nil, answer: "DELETE_THIS_SYNTHETIC_REPLY")
        store.didFinish(handle: first, outcome: .completed(finishReason: "stop"))
        store.deleteMessage(chatID: id, messageID: first.targetMessageID)
        store.updateDraft(chatID: id) { $0.text = "Second question" }
        #expect(store.send(chatID: id) == .started)
        let body = String(decoding: try RequestBuilder().encode(try #require(engine.starts.last).snapshot.body), as: UTF8.self)
        #expect(!body.contains("DELETE_THIS_SYNTHETIC_REPLY"))
        #expect(body.contains("First question") && body.contains("Second question"))
    }

    /// Removing the original user input cancels a regeneration candidate and keeps the earlier completed reply.
    @Test func deletingRegenerationInputInvalidatesCandidate() throws {
        let engine = RepeatDeleteEngine()
        let store = makeStore(engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Original request" }
        #expect(store.send(chatID: id) == .started)
        let first = try #require(engine.starts.last)
        let userID = try #require(store.chats[0].messages.first?.id)
        store.didAppend(handle: first, thought: nil, answer: "Original completed answer")
        store.didFinish(handle: first, outcome: .completed(finishReason: "stop"))
        #expect(store.regenerate(chatID: id, messageID: first.targetMessageID) == .started)
        let candidate = try #require(engine.starts.last)
        store.deleteMessage(chatID: id, messageID: userID)
        #expect(engine.cancelled == [id])
        store.didAppend(handle: candidate, thought: nil, answer: "Late replacement")
        store.didFinish(handle: candidate, outcome: .completed(finishReason: "stop"))
        #expect(!store.chats[0].messages.contains { $0.id == userID })
        #expect(store.chats[0].messages.first?.answerText == "Original completed answer")
    }

    /// Provider finish_reason length keeps the text and completed state, identifying a settings warning rather than a failed request.
    @Test func outputLimitRetainsStoryAsCompletedWarning() throws {
        let engine = RepeatDeleteEngine()
        let store = makeStore(engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Write a long story" }
        #expect(store.send(chatID: id) == .started)
        let handle = try #require(engine.starts.last)
        store.didAppend(handle: handle, thought: nil, answer: "Retained partial story")
        store.didFinish(handle: handle, outcome: .completed(finishReason: "length"))
        let message = try #require(store.chats[0].messages.last)
        #expect(message.state == .completed)
        #expect(message.answerText == "Retained partial story")
        #expect(message.error?.isOutputLimitNotice == true)
        #expect(message.error?.message.contains("Generation token limit") == true)
    }

    /// Builds the real serializer/store with synthetic loopback presets and no network work.
    private func makeStore(_ engine: RepeatDeleteEngine) -> ChatsStore {
        var settings = LocalProviderPresets.settings
        settings.defaultImageProviderID = LocalProviderPresets.imageID
        return ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
    }

    /// Materializes a tiny valid image solely for executable store decoding paths.
    private func png() throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1,pixelsHigh:1,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:4,bitsPerPixel:32))
        bitmap.setColor(.blue,atX:0,y:0)
        return try #require(bitmap.representation(using:.png,properties:[:]))
    }
}

/// Captures attempts and cancellation while each test controls the completion order.
@MainActor
private final class RepeatDeleteEngine: OperationEngine {
    var starts:[OperationHandle]=[]
    var cancelled:[UUID]=[]
    /// Records immutable attempt inputs without contacting services.
    func start(handle:OperationHandle,observer:any OperationObserver){starts.append(handle)}
    /// Records cancellation; tests can subsequently deliver late callbacks.
    func cancel(chatID:UUID){cancelled.append(chatID)}
}
