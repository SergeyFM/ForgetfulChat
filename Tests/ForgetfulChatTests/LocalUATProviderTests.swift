// LocalUATProviderTests.swift — verifies credential-free UAT presets, legacy decoding and RAM-only native image requests.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat

/// Covers the observable requests and responses of the bundled loopback providers without contacting a service.
struct LocalUATProviderTests {
    /// The requested image profile uses the loopback model, size and step count and is the fresh-settings default.
    @Test func zImagePresetAndDefault() throws {
        let provider = LocalProviderPresets.zImage
        #expect(provider.name == "Z-Image Turbo")
        #expect(provider.baseURL == "http://127.0.0.1:8420")
        #expect(provider.imagePath == "mfluxible/v1/images/generations")
        #expect(provider.apiFormat == .mflux)
        #expect(provider.modelID == "z-image-turbo")
        #expect(provider.sizes == ["512x512"])
        #expect(provider.defaultSize == "512x512")
        #expect(provider.extraJSON == #"{"steps":9}"#)
        #expect(ConfigValidator.validateImageProvider(provider).isEmpty)
        let settings = LocalProviderPresets.settings
        #expect(settings.imageProvider?.id == LocalProviderPresets.imageID)
        #expect(settings.additionalImageProviders.contains(provider))
        #expect(settings.defaultImageProviderID == provider.id)
        #expect(settings.resolvedDefaultImageProviderID == provider.id)
        let request = try RequestBuilder().buildImageRequest(chatID: UUID(), prompt: "A red circle on white", size: nil,
                                                             imageProvider: provider, settings: settings)
        #expect(request.operationPath == "mfluxible/v1/images/generations")
        #expect(request.body["model"] == nil)
        #expect(request.body["width"] == .number(512) && request.body["height"] == .number(512))
        #expect(request.body["steps"] == .number(9))
        #expect(request.body["response_format"] == nil)
        #expect(request.body["guidance"] == nil)
        #expect(request.body["stream"] == .bool(false))
        #expect(request.reissued().imageAPIFormat == .mflux)
        #expect(request.reissued().body["steps"] == .number(9))
        #expect(request.reissued().body == request.body)
        #expect(LocalProviderPresets.addingMissing(to: settings) == settings)
    }

    /// Startup reuses a customized profile at the same loopback endpoint and points the absent default to it.
    @Test func customZImageEndpointIsReusedAsDefault() {
        var settings = AppSettings.initial
        var customized = LocalProviderPresets.zImage
        customized.id = UUID()
        customized.name = "My Z-Image service"
        settings.additionalImageProviders = [customized]
        let updated = LocalProviderPresets.addingMissing(to: settings)
        let matches = updated.allImageProviders.filter {
            $0.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == LocalProviderPresets.zImage.baseURL
        }
        #expect(matches == [customized])
        #expect(updated.defaultImageProviderID == customized.id)
        #expect(updated.resolvedDefaultImageProviderID == customized.id)
        customized.baseURL += "/v1/"
        customized.apiFormat = .openAI
        settings.additionalImageProviders = [customized]
        let legacy = LocalProviderPresets.addingMissing(to: settings)
        #expect(legacy.additionalImageProviders == [customized])
        #expect(legacy.defaultImageProviderID == customized.id)
    }

    /// Bundled defaults are valid, contain the requested local services and never include credentials.
    @Test func testPresetsAreValidAndCredentialFree() {
        let settings = LocalProviderPresets.settings
        #expect(ConfigValidator.validateSettings(settings).isEmpty)
        #expect(settings.providers.count == 1)
        #expect(settings.providers.first?.selectedModelID == "Qwen3.8-27B-U-MLX-8bit")
        #expect(settings.providers.first?.auth.secret == "")
        #expect(settings.imageProvider?.auth.secret == "")
        #expect(settings.imageProvider?.apiFormat == .stableDiffusion)
        #expect(settings.allImageProviders.contains { $0.id == LocalProviderPresets.zImageID })
        #expect(settings.defaultImageProviderID == LocalProviderPresets.zImageID)
        #expect(AppSettings.initial.providers.isEmpty)
    }

    /// Supplementing the local image profiles is idempotent and preserves a user's primary image profile and saved chat edits.
    @Test func testAddingPresetsPreservesExistingConfiguration() {
        var settings = LocalProviderPresets.settings
        settings.providers[0].name = "My customized local provider"
        var existing = ImageProviderConfig()
        existing.modelID = "synthetic-image-model"
        settings.imageProvider = existing
        let updated = LocalProviderPresets.addingMissing(to: settings)
        #expect(updated.providers == settings.providers)
        #expect(updated.imageProvider == existing)
        #expect(updated.additionalImageProviders == [LocalProviderPresets.zImage, LocalProviderPresets.image])
        #expect(updated.resolvedDefaultImageProviderID == LocalProviderPresets.zImageID)
        #expect(LocalProviderPresets.addingMissing(to: updated) == updated)
    }

    /// A pre-UAT image configuration decodes as OpenAI and round-trips without requiring migration or rewriting.
    @Test func testLegacyImageSettingsDefaultToOpenAI() throws {
        var provider = ImageProviderConfig()
        provider.modelID = "synthetic-image-model"
        let encoded = try JSONEncoder().encode(provider)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "apiFormat")
        let legacy = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(ImageProviderConfig.self, from: legacy)
        #expect(decoded.apiFormat == .openAI)
        #expect(decoded == provider)
        #expect(ConfigValidator.validateImageProvider(decoded).isEmpty)
    }

    /// Native Stable Diffusion receives one prompt and safe generation controls, with no OpenAI-only fields or disk saves.
    @Test func testNativeRequestAndReplayKeepProtocol() throws {
        let settings = LocalProviderPresets.settings
        let provider = try #require(settings.imageProvider)
        let snapshot = try RequestBuilder().buildImageRequest(chatID: UUID(), prompt: "A butterfly in a tree", size: nil,
                                                             imageProvider: provider, settings: settings)
        #expect(snapshot.operationPath == "sdapi/v1/txt2img")
        #expect(snapshot.body["prompt"] == .string("A butterfly in a tree"))
        #expect(snapshot.body["width"] == .number(512))
        #expect(snapshot.body["height"] == .number(512))
        #expect(snapshot.body["save_images"] == .bool(false))
        #expect(snapshot.body["do_not_save_samples"] == .bool(true))
        #expect(snapshot.body["do_not_save_grid"] == .bool(true))
        #expect(snapshot.body["model"] == nil)
        #expect(snapshot.body["response_format"] == nil)
        #expect(snapshot.body["messages"] == nil)
        #expect(snapshot.headers["Authorization"] == nil)
        #expect(snapshot.reissued().imageAPIFormat == .stableDiffusion)
        #expect(snapshot.reissued().body == snapshot.body)
    }

    /// User parameters cannot request provider-side saves, scripts, unbounded batches or oversized outputs.
    @Test func testNativeParametersRejectPersistenceAndOversizedImages() throws {
        for extra in [#"{"save_images":true}"#, #"{"do_not_save_samples":false}"#,
                      #"{"batch_size":100}"#, #"{"script_name":"arbitrary"}"#,
                      #"{"steps":1000}"#] {
            var settings = LocalProviderPresets.settings
            settings.imageProvider?.extraJSON = extra
            let provider = try #require(settings.imageProvider)
            #expect(!ConfigValidator.validateImageProvider(provider).isEmpty)
            #expect(throws: RequestBuildError.self) {
                try RequestBuilder().buildImageRequest(chatID: UUID(), prompt: "synthetic", size: nil,
                                                       imageProvider: provider, settings: settings)
            }
        }
        #expect(StableDiffusionParameters.dimensions("8192x8192") == nil)
        #expect(StableDiffusionParameters.dimensions("512x513") == nil)
    }

    /// Native mfluxible captures steps, bounded dimensions and stream=false while rejecting unsupported payload fields.
    @Test func mfluxControlsAreBoundedAndCaptured() throws {
        var provider = LocalProviderPresets.zImage
        var settings = AppSettings.initial
        settings.imageProvider = provider
        let snapshot = try RequestBuilder().buildImageRequest(chatID: UUID(), prompt: "synthetic", size: "768x512",
            imageProvider: provider, settings: settings)
        #expect(snapshot.body["width"] == .number(768))
        #expect(snapshot.withImageResolution("512x768")?.body["height"] == .number(768))
        #expect(snapshot.withImageResolution("512x768")?.body["size"] == nil)
        #expect(snapshot.body["guidance"] == nil)
        #expect(snapshot.withImageResolution("513x512") == nil)
        provider.resolutionStep = 1
        provider.defaultSize = "513x512"
        #expect(!ConfigValidator.validateImageProvider(provider).isEmpty)
        provider.defaultSize = "512x512"
        for invalid in [#"{"stream":true}"#, #"{"steps":201}"#, #"{"steps":1.5}"#, #"{"guidance":"invalid"}"#, #"{"image":"private-file"}"#] {
            provider.extraJSON = invalid
            #expect(!ConfigValidator.validateImageProvider(provider).isEmpty)
        }
        provider.extraJSON = #"{"steps":12}"#
        #expect(snapshot.body["steps"] == .number(9))
        #expect(ConfigValidator.validateImageProvider(provider).isEmpty)
    }

    /// The coordinator decodes only the first native image through the same bounded in-memory image validator.
    @Test @MainActor func testNativeImageEnvelopeIsDelivered() async throws {
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        for y in 0..<2 { for x in 0..<2 { bitmap.setColor(.systemGreen, atX: x, y: y) } }
        let image = try #require(bitmap.representation(using: .png, properties: [:]))
        for format in [ImageAPIFormat.stableDiffusion, .mflux] {
            let envelope: [String: Any] = format == .mflux
                ? ["type": "image", "data": image.base64EncodedString(), "mime_type": "image/png"]
                : ["images": [image.base64EncodedString(), "ignored"]]
            let body = try JSONSerialization.data(withJSONObject: envelope)
            let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: [CoordinatorScriptedChunk(data: body)]))
            var settings = LocalProviderPresets.settings
            if format == .mflux { settings.imageProvider = LocalProviderPresets.zImage }
            let snapshot = try RequestBuilder().buildImageRequest(chatID: UUID(), prompt: "synthetic", size: nil,
                imageProvider: try #require(settings.imageProvider), settings: settings)
            let handle = OperationHandle(opToken: snapshot.opToken, generation: 0, chatID: snapshot.chatID,
                kind: .image, snapshotID: snapshot.id, targetMessageID: UUID(), snapshot: snapshot)
            let observer = NativeImageObserver()
            let coordinator = RequestCoordinator(transport: transport, assetTransfer: nil)
            coordinator.start(handle: handle, observer: observer)
            for _ in 0..<500 {
                if !observer.outcomes.isEmpty { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            guard case .completedImage(let bytes) = try #require(observer.outcomes.first) else {
                Issue.record("Expected bounded native image bytes")
                return
            }
            #expect(bytes == image)
            #expect(observer.outcomes.count == 1)
            #expect(transport.requests.first?.maxBodyBytes == Limits.imageResponseMaxBytes)
        }
    }
}

/// Records native image terminal callbacks without logging provider payloads.
@MainActor
private final class NativeImageObserver: OperationObserver {
    var outcomes: [OperationOutcome] = []
    /// Receives the accepted-response transition without retaining UI state.
    func didBeginStreaming(handle: OperationHandle) {}
    /// Ignores text because native image requests never emit answer deltas.
    func didAppend(handle: OperationHandle, thought: String?, answer: String?) {}
    /// Captures the single terminal result for exact-byte comparison.
    func didFinish(handle: OperationHandle, outcome: OperationOutcome) { outcomes.append(outcome) }
}
