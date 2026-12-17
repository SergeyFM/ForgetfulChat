// ContextualImageBatchTests.swift — explicit story/chat preparation, bounded serial image batches and cancellation.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat

/// Verifies real request snapshots and RAM-only batch transitions with synthetic completion callbacks.
@MainActor
struct ContextualImageBatchTests {
    /// Ambiguous requests stay local and explicit text or vector requests bypass the recreation branch.
    @Test func conservativePhotoIntent() {
        for text in ["Recreate this photo, do not run 40 turns", "Recreate this photo in 2–5 turns",
                     "Recreate this photo 3 or 4 times", "Recreate this photo 2 to 5 times"] {
            #expect(ReferenceMatch.intent(text) == .clarify)
        }
        #expect(ReferenceMatch.intent("Make a single sentence describing this photo") == .ordinary)
        #expect(ReferenceMatch.intent("Draw this photo as an SVG once") == .ordinary)
    }

    /// A deleted question must never make the preceding photo the source of a current-settings retry.
    @Test func deletedQuestionDoesNotReplayReference() throws {
        let settings = LocalProviderPresets.settings
        let engine = ContextBatchEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
        let id = store.newChat()
        let bytes = try png()
        store.updateDraft(chatID: id) {
            $0.text = "Recreate this photo once"
            $0.attachments = [Attachment(id: UUID(), kind: .image(fileName: "dog.png", bytes: bytes, mime: "image/png"), reservedBytes: Int64(bytes.count))]
        }
        #expect(store.send(chatID: id) == .started)
        let timeout = ErrorNotice(message: "Timeout", kind: .timeout(.total))
        let vision = try #require(engine.starts.last)
        store.didFinish(handle: vision, outcome: .failed(timeout))
        #expect(store.chats[0].messages.last?.requestSnapshot == nil)
        store.updateDraft(chatID: id) { $0.text = "What time is it?" }
        #expect(store.send(chatID: id) == .started)
        let chat = try #require(engine.starts.last)
        store.didFinish(handle: chat, outcome: .failed(timeout))
        let user = try #require(store.chats[0].messages.last(where: { $0.role == .user }))
        store.deleteMessage(chatID: id, messageID: user.id)
        guard case .localError = store.regenerate(chatID: id, useCurrentSettings: true) else {
            Issue.record("Rebuilt a request without its source")
            return
        }
        #expect(engine.starts.count == 2)
    }

    /// Large encoded inputs are reduced before constructing data URLs and reserve extra scratch space.
    @Test func largeCandidateReservation() throws {
        var bytes = try png()
        bytes.append(Data(count: 12 * 1024 * 1024))
        let (compact, _) = try VisionBudget.compact(bytes, mime: "image/png", side: 768)
        #expect(compact.count < 1024 * 1024)
        let budget = MemoryBudget()
        #expect(budget.replaceRetainedPayloadBytes(Int64(Limits.sessionPayloadBudgetBytes - 20 * 1024 * 1024)))
        #expect(throws: BudgetError.self) { try budget.reserveRequestBuildPeak(vision: true) }
    }

    /// Optional synthetic loopback check for two actual serial generations and final ranking.
    @Test func localReferenceSearch() async throws {
        guard ProcessInfo.processInfo.environment["FC_RUN_REFERENCE"] == "1" else { return }
        var settings = LocalProviderPresets.settings
        settings.imageBatchLimit = 2
        let model = "Qwen4-35B-A3B-OUnc-oQ6e-splash"
        settings.providers[0].models = [ModelEntry(id: model, isManual: true)]
        settings.providers[0].selectedModelID = model
        settings.providers[0].parameters.outputLimitValue = 2048
        settings.defaultImageProviderID = LocalProviderPresets.zImageID
        let engine = RequestCoordinator(transport: EphemeralStreamTransport(), assetTransfer: nil)
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
        let id = store.newChat()
        try #require(store.generateImage(chatID: id, prompt: "Realistic outdoor photograph of a tan Shiba Inu dog standing in profile on green grass, curled fluffy tail visible over its back, full body.") == .started)
        let sourceDeadline = ProcessInfo.processInfo.systemUptime + 120
        while store.activeOperationCount > 0 && ProcessInfo.processInfo.systemUptime < sourceDeadline {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        guard case .image(let reference)? = store.chats[0].messages.last?.parts.last else {
            store.stop(chatID: id)
            Issue.record("Synthetic dog reference unavailable")
            return
        }
        _ = store.resetChat(chatID: id)
        store.updateDraft(chatID: id) {
            $0.text = "Recreate this image, 2 turns. Pay special attention to the tail."
            $0.attachments = [Attachment(id: UUID(), kind: .image(fileName: "dog.png", bytes: reference.data, mime: reference.mimeType), reservedBytes: Int64(reference.data.count))]
        }
        #expect(store.send(chatID: id) == .started)
        let deadline = ProcessInfo.processInfo.systemUptime + 180
        while store.activeOperationCount > 0 && ProcessInfo.processInfo.systemUptime < deadline {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        if store.activeOperationCount > 0 { store.stop(chatID: id) }
        #expect(store.chats[0].messages.last?.answerText.contains("My closest matches") == true)
        #expect(imageCount(store) == 2)
        for message in store.chats[0].messages where message.role == .assistant {
            #expect(message.error == nil)
            print(message.answerText)
        }
    }

    /// Ambiguous turns wait locally and retain the reference and feature priorities through a short answer.
    @Test func clarifyBeforeReferenceGeneration() throws {
        #expect(ReferenceMatch.intent("recreate this image, 40 turns") == .run(40))
        #expect(ReferenceMatch.intent("Recreate this image, 20 turns or 40 turns") == .clarify)
        #expect(ReferenceMatch.intent("Describe the dog in this image") == .ordinary)
        #expect(ReferenceMatch.intent("Recreate this image once") == .run(1))
        let settings = LocalProviderPresets.settings
        let engine = ContextBatchEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
        let id = store.newChat()
        let bytes = try png()
        store.updateDraft(chatID: id) {
            $0.text = "Recreate this photo. Watch the tail."
            $0.attachments = [Attachment(id: UUID(), kind: .image(fileName: "dog.png", bytes: bytes, mime: "image/png"), reservedBytes: Int64(bytes.count))]
        }
        #expect(store.send(chatID: id) == .started)
        #expect(engine.starts.isEmpty)
        #expect(store.chats[0].messages.last?.answerText.contains("once or") == true)
        store.updateDraft(chatID: id) { $0.text = "40 turns" }
        #expect(store.send(chatID: id) == .started)
        let vision = try #require(engine.starts.last)
        let wire = String(decoding: try RequestBuilder().encode(vision.snapshot.body), as: UTF8.self)
        #expect(wire.contains("Watch the tail") && wire.contains("base64,"))
        store.didAppend(handle: vision, thought: nil, answer: "invalid")
        store.didFinish(handle: vision, outcome: .completed(finishReason: "stop"))
        let repair = try #require(engine.starts.last)
        #expect(repair.kind == .chat && engine.starts.count == 2)
        store.didAppend(handle: repair, thought: nil, answer: #"{"review":"dog","score":0,"prompt":"dog"}"#)
        store.didFinish(handle: repair, outcome: .completed(finishReason: "stop"))
        let first = try #require(engine.starts.last)
        #expect(store.chats[0].messages.last?.answerText == "Image #1 of 40")
        store.stop(chatID: id)
        store.didFinish(handle: first, outcome: .completedImage(bytes))
        #expect(engine.starts.count == 3 && store.activeOperationCount == 0)
    }

    /// Simulates all 101 calls, checking reference order, feedback reuse, requested emphasis and final ranking.
    @Test func fiftyTurnReferenceLoop() throws {
        let settings = LocalProviderPresets.settings
        let engine = ContextBatchEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
        let id = store.newChat()
        let bytes = try png()
        store.updateDraft(chatID: id) {
            $0.text = "generate images in loop until the generated image is as close to the attached one as possible. pay speciall attention to the tail. 50 turns"
            $0.attachments = [Attachment(id: UUID(), kind: .image(fileName: "dog.png", bytes: bytes, mime: "image/png"), reservedBytes: Int64(bytes.count))]
        }
        try #require(store.send(chatID: id) == .started)
        for turn in 0...50 {
            let vision = try #require(engine.starts.last)
            try #require(vision.kind == .chat)
            #expect(vision.snapshot.body["tools"] == nil)
            let wire = String(decoding: try RequestBuilder().encode(vision.snapshot.body), as: UTF8.self)
            #expect(wire.contains("attention to the tail"))
            #expect(wire.components(separatedBy: "base64,").count == (turn == 0 ? 2 : 3))
            let score = [5:99, 9:98, 45:97][turn] ?? 22
            let reply = #"{"review":"curved tail","similarity_score":\#(score),"prompt":"dog with curved tail \#(turn)"}"#
            store.didAppend(handle: vision, thought: nil, answer: reply)
            store.didFinish(handle: vision, outcome: .completed(finishReason: "stop"))
            if turn == 50 { break }
            let image = try #require(engine.starts.last)
            try #require(image.kind == .image)
            #expect(image.snapshot.body["prompt"] == .string("dog with curved tail \(turn)"))
            #expect(store.chats[0].messages.last?.answerText == "Image #\(turn+1) of 50")
            store.didFinish(handle: image, outcome: .completedImage(bytes))
        }
        #expect(engine.starts.count == 101)
        #expect(imageCount(store) == 50)
        #expect(store.chats[0].messages.last?.answerText.contains("#5, #9, #45") == true)
        let prompts = store.chats[0].messages.compactMap(\.candidatePrompt)
        #expect(prompts == (0..<50).map { "dog with curved tail \($0)" })
        let html = String(decoding: try ChatHTMLExporter.data(for: store.chats[0]), as: UTF8.self)
        #expect(html.components(separatedBy: "<strong>Generation prompt</strong>").count == 51)
        #expect(html.contains("<pre>dog with curved tail 49</pre>"))
        #expect(!html.contains("<pre>dog with curved tail 50</pre>"))
        let scores = store.chats[0].messages.compactMap(\.similarityScore)
        #expect(scores.count == 50 && scores[4] == 99 && scores[8] == 98 && scores[44] == 97)
        #expect(store.chats[0].messages.first?.photos.first?.photoCaption == "dog.png")
        #expect(store.activeOperationCount == 0)
        store.updateDraft(chatID: id) { $0.text = "Which were the best?" }
        try #require(store.send(chatID: id) == .started)
        let followUp = try #require(engine.starts.last)
        let context = String(decoding: try RequestBuilder().encode(followUp.snapshot.body), as: UTF8.self)
        #expect(context.contains("#5=99.0, #9=98.0, #45=97.0"))
        #expect(!context.contains("base64,"))
    }

    /// Real encoded inputs exercise adaptive wire dimensions and output reservation.
    @Test func referenceFeedbackAndVisionBudget() throws {
        var settings = LocalProviderPresets.settings
        settings.imageBatchLimit = 3
        settings.providers[0].imageActionMode = .disabled
        settings.providers[0].parameters = ProviderParams(outputLimitName: .maxTokens, outputLimitValue: 256, contextWindowTokens: 1024)
        let engine = ContextBatchEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
        let id = store.newChat()
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let pixels = try #require(bitmap.bitmapData)
        memset(pixels, 255, bitmap.bytesPerRow * 1024)
        let white = try #require(bitmap.representation(using: .png, properties: [:]))
        let attachment = Attachment(id: UUID(), kind: .image(fileName: "white.png", bytes: white, mime: "image/png"), reservedBytes: Int64(white.count))
        store.updateDraft(chatID: id) { $0.text = "snow"; $0.attachments = [attachment] }
        #expect(store.send(chatID: id) == .started)
        let snapshot = try #require(engine.starts.last?.snapshot)
        let stats = RequestStatistics(snapshot: snapshot)
        #expect(stats.outputLimit == 256)
        #expect(try #require(stats.contextEstimate) <= 768)
        guard case .array(let messages)? = snapshot.body["messages"], case .object(let fields)? = messages.last,
              case .array(let parts)? = fields["content"], case .object(let item)? = parts.last,
              case .object(let image)? = item["image_url"], case .string(let url)? = image["url"] else {
            Issue.record("Missing wire image")
            return
        }
        #expect(url.hasPrefix("data:image/jpeg;base64,"))
    }

    /// New sessions use exclusive defaults; valid prior selections still win, and deleting all chats restores defaults.
    @Test func newChatsUseDefaultsWhenPreviousChoicesAreUnavailable() throws {
        var settings = LocalProviderPresets.settings
        var chat = LocalProviderPresets.chat
        chat.id = UUID()
        chat.name = "Other chat"
        var image = LocalProviderPresets.image
        image.id = UUID()
        settings.providers.insert(chat, at: 0)
        settings.additionalImageProviders = [image]
        settings.defaultChatProviderID = chat.id
        settings.defaultImageProviderID = image.id
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: ContextBatchEngine())
        let first = store.newChat()
        #expect(store.chats[0].providerID == chat.id)
        #expect(store.chats[0].imageProviderID == image.id)
        settings.defaultChatProviderID = LocalProviderPresets.chatID
        settings.defaultImageProviderID = LocalProviderPresets.imageID
        let second = store.newChat()
        #expect(store.chats[1].providerID == chat.id)
        #expect(store.chats[1].imageProviderID == image.id)
        store.deleteChat(chatID: first)
        store.deleteChat(chatID: second)
        _ = store.newChat()
        #expect(store.chats[0].providerID == LocalProviderPresets.chatID)
        #expect(store.chats[0].imageProviderID == LocalProviderPresets.imageID)
    }

    /// Story requests prepare exactly one text prompt then reuse it in three distinct-seed serial requests.
    @Test func butterflyStoryProducesThreeImagesFromOnePreparedPrompt() throws {
        var settings = LocalProviderPresets.settings
        settings.defaultImageProviderID = LocalProviderPresets.imageID
        settings.imagePromptInstructions = "Return one image prompt from the supplied story."
        let engine = ContextBatchEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "write a story about a butterfly" }
        #expect(store.send(chatID: id) == .started)
        let storyHandle = try #require(engine.starts.last)
        let story = "A blue butterfly rescued a lost firefly in a moonlit garden."
        store.didAppend(handle: storyHandle, thought: "PRIVATE_STORY_THOUGHT", answer: story)
        store.didFinish(handle: storyHandle, outcome: .completed(finishReason: "stop"))
        store.updateDraft(chatID: id) { $0.text = "generate 3 pictures based on the story" }
        #expect(store.send(chatID: id) == .started)
        let preparation = try #require(engine.starts.last)
        #expect(preparation.kind == .chat)
        let body = String(decoding: try RequestBuilder().encode(preparation.snapshot.body), as: UTF8.self)
        #expect(body.contains(story))
        #expect(body.contains("write a story about a butterfly"))
        #expect(body.contains(settings.imagePromptInstructions))
        #expect(!body.contains("PRIVATE_STORY_THOUGHT"))
        let prompt = "A blue butterfly and glowing firefly above a moonlit garden, storybook illustration."
        try finishImageToolPlan(Array(repeating: prompt, count: 3), handle: preparation, store: store)
        store.updateDraft(chatID: id) { $0.text = "new unsent draft" }
        var seeds: Set<Double> = []
        for index in 0..<3 {
            let image = try #require(engine.starts.last)
            #expect(image.kind == .image)
            #expect(image.snapshot.body["prompt"] == .string(prompt))
            guard case .number(let seed) = image.snapshot.body["seed"] else {
                Issue.record("Native SD batch requires explicit distinct seeds")
                return
            }
            #expect(seeds.insert(seed).inserted)
            #expect(store.activeOperations.count == 1)
            store.didFinish(handle: image, outcome: .completedImage(try png()))
            store.didFinish(handle: image, outcome: .completedImage(try png())) // Late duplicate cannot admit another image.
            #expect(engine.starts.count == 3 + min(index + 1, 2))
        }
        #expect(engine.starts.filter { $0.kind == .chat }.count == 2)
        #expect(engine.starts.filter { $0.kind == .image }.count == 3)
        #expect(store.activeOperations.isEmpty)
        #expect(store.chats[0].messages.filter { $0.role == .user && $0.generatedImagePrompt != nil }.count == 1)
        let transcript = store.chats[0].transcriptMessages
        #expect(transcript.compactMap(\.candidatePrompt) == Array(repeating: prompt, count: 3))
        #expect(!transcript.contains { $0.role == .user && $0.answerText == prompt })
        #expect(transcript.contains { $0.answerText == "generate 3 pictures based on the story" })
        #expect(imageCount(store) == 3)
        #expect(store.chats[0].draft.text == "new unsent draft")
    }

    /// Whole-chat requests use eligible prior text and prepare one prompt for both singular and plural forms.
    @Test func chatRequestsAnalyzeConversationBeforeGenerating() throws {
        for command in ["generate an image based on the chat", "generate 2 images based on the chat"] {
            let engine = ContextBatchEngine()
            var settings = LocalProviderPresets.settings
            settings.defaultImageProviderID = LocalProviderPresets.imageID
            let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
            let id = store.newChat()
            store.updateDraft(chatID: id) { $0.text = "Let's discuss a red butterfly" }
            #expect(store.send(chatID: id) == .started)
            let old = try #require(engine.starts.last)
            store.didAppend(handle: old, thought: "PRIVATE_CONTEXT_THOUGHT", answer: "The red butterfly lives beside a blue river.")
            store.didFinish(handle: old, outcome: .completed(finishReason: "stop"))
            store.updateDraft(chatID: id) {
                $0.text = command
                $0.attachments = [Attachment(id: UUID(), kind: .text(fileName: "private.txt", text: "PRIVATE_ATTACHMENT", truncated: false), reservedBytes: 18)]
            }
            #expect(store.send(chatID: id) == .started)
            let handle = try #require(engine.starts.last)
            #expect(handle.kind == .chat)
            let body = String(decoding: try RequestBuilder().encode(handle.snapshot.body), as: UTF8.self)
            #expect(body.contains("red butterfly"))
            #expect(body.contains("blue river"))
            #expect(!body.contains("PRIVATE_CONTEXT_THOUGHT"))
            #expect(body.contains("PRIVATE_ATTACHMENT"))
            #expect(store.chats[0].draft.attachments.isEmpty)
            #expect(store.chats[0].messages.last(where: { $0.role == .user })?.attachments.count == 1)
            try finishImageToolPlan(Array(repeating: "Red butterfly above a blue river.", count: command.contains("2") ? 2 : 1), handle: handle, store: store)
            #expect(engine.starts.last?.kind == .image)
            store.stop(chatID: id)
        }
    }

    /// Stop and transport failure retain completed images while discarding remaining explicit batch admissions.
    @Test func stoppingOrFailingSecondImageDropsRemainder() throws {
        for stop in [true, false] {
            let engine = ContextBatchEngine()
            var settings = LocalProviderPresets.settings
            settings.defaultImageProviderID = LocalProviderPresets.imageID
            let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
            let id = store.newChat()
            store.updateDraft(chatID: id) { $0.text = "A butterfly in a garden" }
            #expect(store.send(chatID: id) == .started)
            let first = try #require(engine.starts.last)
            store.didAppend(handle: first, thought: nil, answer: "A butterfly in a garden")
            store.didFinish(handle: first, outcome: .completed(finishReason: "stop"))
            store.updateDraft(chatID: id) { $0.text = "generate 3 pictures based on the story" }
            #expect(store.send(chatID: id) == .started)
            let prep = try #require(engine.starts.last)
            try finishImageToolPlan(Array(repeating: "Butterfly in a garden, illustration.", count: 3), handle: prep, store: store)
            let image1 = try #require(engine.starts.last)
            store.didFinish(handle: image1, outcome: .completedImage(try png()))
            let image2 = try #require(engine.starts.last)
            if stop { store.stop(chatID: id) }
            else { store.didFinish(handle: image2, outcome: .failed(.init(message: "Synthetic failure", kind: .transport("synthetic")))) }
            store.didFinish(handle: image2, outcome: .completedImage(try png()))
            #expect(engine.starts.filter { $0.kind == .image }.count == 2)
            #expect(imageCount(store) == 1)
            #expect(store.activeOperations.isEmpty)
        }
    }

    /// Empty context can produce clarification; invalid tool counts never admit image generation.
    @Test func invalidToolCountsNeverStartImages() throws {
        for count in [0, 100] {
            let engine = ContextBatchEngine()
            var settings = LocalProviderPresets.settings
            settings.defaultImageProviderID = LocalProviderPresets.imageID
            let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
            let id = store.newChat()
            store.updateDraft(chatID: id) { $0.text = "generate pictures based on the story" }
            #expect(store.send(chatID: id) == .started)
            let handle = try #require(engine.starts.last)
            let invalidPrompts = Array(repeating: "Synthetic butterfly", count: count)
            try finishImageToolPlan(invalidPrompts, handle: handle, store: store)
            let repair = try #require(engine.starts.last)
            #expect(repair.opToken != handle.opToken)
            try finishImageToolPlan(invalidPrompts, handle: repair, store: store)
            #expect(engine.starts.count == 2)
            #expect(engine.starts.allSatisfy { $0.kind == .chat })
            #expect(store.chats[0].messages.flatMap(\.parts).contains { if case .error = $0 { return true }; return false })
        }
    }

    /// Builds one valid tiny fixture in RAM, avoiding any Save action or shared clipboard.
    private func png() throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        for y in 0..<2 { for x in 0..<2 { bitmap.setColor(NSColor(deviceRed: 0, green: 0, blue: 1, alpha: 1), atX: x, y: y) } }
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }

    /// Counts visible successful image parts after serial completion or cancellation.
    private func imageCount(_ store: ChatsStore) -> Int {
        store.chats.flatMap(\.messages).flatMap(\.parts).filter { if case .image = $0 { return true }; return false }.count
    }
}

/// Records serial admissions while the test controls callback timing and stale deliveries.
@MainActor private final class ContextBatchEngine: OperationEngine {
    var starts: [OperationHandle] = []
    /// Captures the immutable snapshot without starting network work.
    func start(handle: OperationHandle, observer: any OperationObserver) { starts.append(handle) }
    /// Has no background task to cancel.
    func cancel(chatID: UUID) {}
}

/// Delivers a complete native image action while leaving provider execution under each store test's control.
@MainActor
func finishImageToolPlan(_ prompts: [String], handle: OperationHandle, store: ChatsStore) throws {
    let arguments = String(decoding: try JSONSerialization.data(withJSONObject: ["mode": Set(prompts).count > 1 ? "different_scenes" : "same_scene", "images": prompts.map { ["prompt": $0] }]), as: UTF8.self)
    store.didReceiveImageToolCall(handle: handle, arguments: arguments)
    store.didFinish(handle: handle, outcome: .completed(finishReason: "tool_calls"))
}
