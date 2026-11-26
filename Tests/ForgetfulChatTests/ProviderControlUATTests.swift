// ProviderControlUATTests.swift — selected-draft test actions with synthetic transports and no persistent settings.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Covers provider-test controls independently of unrelated invalid drafts and primary-image selection.
@MainActor
struct ProviderControlUATTests {
    /// A valid Qwen draft previews offline and tests directly even when another profile prevents Save.
    @Test func selectedChatTestIgnoresUnrelatedInvalidDraft() async throws {
        let event = "data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"OK\"},\"finish_reason\":\"stop\"}]}\r\n\r\ndata: [DONE]\r\n\r\n"
        let transport = ScriptedTransport(response: .init(chunks: [.init(data: Data(event.utf8))]))
        let shell = AppShellModel(repository: ProviderControlRepository(), transport: transport)
        shell.settingsStore.beginDraft()
        shell.settingsStore.updateDraft { $0.additionalImageProviders.append(ImageProviderConfig(name: "Unfinished image profile")) }
        #expect(!shell.settingsStore.issues.isEmpty)
        let provider = LocalProviderPresets.chat
        #expect(shell.providerConnectionPreview(providerID: provider.id) != nil)
        #expect(transport.requests.isEmpty)
        #expect(await shell.testProviderConnection(providerID: provider.id) == .succeeded)
        #expect(transport.requests.count == 1)
        #expect(transport.requests.first?.url.path.hasSuffix("chat/completions") == true)
        #expect(shell.chatsStore.chats.isEmpty)
        shell.settingsStore.updateDraft { $0.providers[0].baseURL = "invalid" }
        #expect(shell.providerConnectionPreview(providerID: provider.id) == nil)
        guard case .failed = await shell.testProviderConnection(providerID: provider.id) else {
            Issue.record("Invalid selected provider must fail visibly")
            return
        }
        #expect(transport.requests.count == 1)
    }

    /// An additional native SD profile can test without Preview first; requests use distinct seeds and its endpoint.
    @Test func additionalStableDiffusionTestsDirectlyWithFreshSeeds() async throws {
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        let data = try JSONSerialization.data(withJSONObject: ["images": [png.base64EncodedString()]])
        let transport = ScriptedTransport(response: .init(chunks: [.init(data: data)]))
        let shell = AppShellModel(repository: ProviderControlRepository(), transport: transport)
        shell.settingsStore.beginDraft()
        var sd = LocalProviderPresets.image
        sd.id = UUID()
        sd.name = "Additional synthetic SD"
        sd.baseURL = "http://127.0.0.1:9876"
        shell.settingsStore.updateDraft {
            $0.imageProvider = ImageProviderConfig(name: "Unfinished primary")
            $0.additionalImageProviders = [sd]
        }
        #expect(!shell.settingsStore.issues.isEmpty)
        #expect(await shell.testImageProvider(providerID: sd.id) == .succeeded)
        #expect(await shell.testImageProvider(providerID: sd.id) == .succeeded)
        #expect(transport.requests.count == 2)
        let bodies = try transport.requests.map { request in
            let body = try #require(request.body)
            return try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        }
        #expect(bodies[0]["seed"] as? Int != bodies[1]["seed"] as? Int)
        #expect(transport.requests.allSatisfy { $0.url.port == 9876 && $0.url.path == "/sdapi/v1/txt2img" })
        #expect(shell.imageProviderPreview(providerID: sd.id) != nil)
        #expect(transport.requests.count == 2)
        #expect(shell.chatsStore.chats.isEmpty)
    }
}

/// Supplies only credential-free local presets; Save is never invoked by these checks.
private final class ProviderControlRepository: ConfigRepository, @unchecked Sendable {
    /// Supplies known valid profiles without accessing host settings.
    func load() -> ConfigLoadState { .loaded(LocalProviderPresets.settings) }
    /// Has no persistent destination.
    func save(_ settings: AppSettings) async throws {}
    /// Has no persistent state to reset.
    func resetToDefaults() async throws {}
    /// Creates no temporary files.
    func cleanStaleTempFiles() {}
}
