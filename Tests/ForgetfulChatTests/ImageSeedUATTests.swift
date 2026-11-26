// ImageSeedUATTests.swift — synthetic seed freshness and captured image-prompt destination regressions.
import Foundation
import Testing
@testable import ForgetfulChat

/// Verifies fresh supported image seeds without service calls, persisted state or prompt rerouting.
@MainActor
struct ImageSeedUATTests {
    /// Native SD requests override a fixed configured seed and allocate distinct provider-safe values.
    @Test func stableDiffusionRequestsReceiveDistinctSeeds() throws {
        var settings = LocalProviderPresets.settings
        settings.defaultImageProviderID = LocalProviderPresets.imageID
        settings.imageProvider?.extraJSON = "{\"seed\":42,\"steps\":12}"
        let provider = try #require(settings.imageProvider)
        var seeds = Set<Double>()
        for _ in 0..<100 {
            let request = try RequestBuilder().buildImageRequest(chatID: UUID(), prompt: "Synthetic image prompt",
                size: nil, imageProvider: provider, settings: settings)
            guard case .number(let seed) = request.body["seed"] else {
                Issue.record("Native SD requests need an explicit fresh seed")
                return
            }
            #expect(seed >= 0 && seed <= Double(Int32.max) && seed.rounded() == seed)
            #expect(seed != 42)
            #expect(seeds.insert(seed).inserted)
            #expect(request.body["steps"] == .number(12))
        }
    }

    /// Standard image APIs keep their standard body; explicitly configured compatible seed fields refresh.
    @Test func openAISeedIsOnlySentWhenConfigured() throws {
        var settings = LocalProviderPresets.settings
        settings.defaultImageProviderID = LocalProviderPresets.imageID
        var provider = try #require(settings.imageProvider)
        provider.apiFormat = .openAI
        provider.modelID = "synthetic-image-model"
        provider.imagePath = "images/generations"
        settings.imageProvider = provider
        let standard = try RequestBuilder().buildImageRequest(chatID: UUID(), prompt: "Synthetic prompt",
            size: nil, imageProvider: provider, settings: settings)
        #expect(standard.body["seed"] == nil)
        #expect(standard.reissuedForImageGeneration().body["seed"] == nil)
        provider.extraJSON = "{\"seed\":42}"
        settings.imageProvider = provider
        let first = try RequestBuilder().buildImageRequest(chatID: UUID(), prompt: "Synthetic prompt",
            size: nil, imageProvider: provider, settings: settings)
        let next = first.reissuedForImageGeneration()
        #expect(first.body["seed"] != .number(42))
        #expect(next.body["seed"] != first.body["seed"])
        #expect(first.reissued().body == first.body)
    }

    /// The visible image prompt captures its destination, while retries/regeneration change only seed and attempt IDs.
    @Test func imagePromptAttributionAndExplicitReplaysRemainBoundToOriginalRequest() throws {
        var settings = LocalProviderPresets.settings
        settings.defaultImageProviderID = LocalProviderPresets.imageID
        let provider = try #require(settings.imageProvider)
        let engine = ImageSeedTestEngine()
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
        let id = store.newChat()
        #expect(store.generateImage(chatID: id, prompt: "A synthetic blue bicycle") == .started)
        let original = try #require(engine.starts.last)
        let user = try #require(store.chats[0].messages.first)
        #expect(user.generatedImagePrompt == "A synthetic blue bicycle")
        #expect(user.operationKind == .image)
        #expect(user.requestSnapshot?.providerID == provider.id)
        #expect(user.requestSnapshot?.modelID == provider.modelID)
        store.didFinish(handle: original, outcome: failure())
        #expect(store.retry(chatID: id) == .started)
        let retry = try #require(engine.starts.last)
        #expect(retry.snapshot.body["seed"] != original.snapshot.body["seed"])
        try assertSameImageInputsExceptSeed(original.snapshot, retry.snapshot)
        store.didFinish(handle: retry, outcome: failure())
        #expect(store.regenerate(chatID: id) == .started)
        let regeneration = try #require(engine.starts.last)
        #expect(regeneration.snapshot.body["seed"] != retry.snapshot.body["seed"])
        try assertSameImageInputsExceptSeed(retry.snapshot, regeneration.snapshot)
        store.didFinish(handle: regeneration, outcome: failure())
        store.updateDraft(chatID: id) { $0.text = "An ordinary chat question" }
        #expect(store.send(chatID: id) == .started)
        let chatRequest = try #require(engine.starts.last)
        let messages = try #require(chatRequest.snapshot.body["messages"])
        guard case .array(let turns) = messages else { Issue.record("Missing chat turns"); return }
        let conversation = turns.filter { turn in
            guard case .object(let fields) = turn else { return false }
            return fields["role"] != .string("system")
        }
        #expect(conversation == [.object(["role": .string("user"), "content": .string("An ordinary chat question")])])
        #expect(chatRequest.snapshot.body["tools"] == .array([ImageActionPlan.tool]))
    }

    /// Compares captured destination/auth/prompt/parameters without exposing fixture payloads in the UI.
    private func assertSameImageInputsExceptSeed(_ first: RequestSnapshot, _ second: RequestSnapshot) throws {
        var firstBody = first.body
        var secondBody = second.body
        firstBody.removeValue(forKey: "seed")
        secondBody.removeValue(forKey: "seed")
        #expect(firstBody == secondBody)
        #expect(first.providerID == second.providerID)
        #expect(first.modelID == second.modelID)
        #expect(first.baseURL == second.baseURL)
        #expect(first.operationPath == second.operationPath)
        #expect(first.headers == second.headers)
        #expect(first.opToken != second.opToken)
    }

    /// Supplies an explicit terminal result without a live response or image decoder.
    private func failure() -> OperationOutcome {
        .failed(ErrorNotice(message: "Synthetic seed test failure", kind: .transport("synthetic")))
    }
}

/// Captures admitted operations while the test drives their terminal callbacks.
@MainActor
private final class ImageSeedTestEngine: OperationEngine {
    private(set) var starts: [OperationHandle] = []
    /// Records a bounded immutable request without contacting a provider.
    func start(handle: OperationHandle, observer: any OperationObserver) { starts.append(handle) }
    /// No asynchronous fixture work remains to cancel.
    func cancel(chatID: UUID) {}
}
