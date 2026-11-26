// HTTPProviderPolicyTests.swift — configured API schemes and backwards-compatible removal of the HTTP opt-in.
import Foundation
import Testing
@testable import ForgetfulChat

/// Verifies that URL choice controls transport without retaining a redundant provider preference.
struct HTTPProviderPolicyTests {
    /// Current chat/image settings omit the retired flag and decode without requiring it.
    @Test func currentSettingsOmitRetiredHTTPFlag() throws {
        let original = LocalProviderPresets.settings
        let encoded = try JSONEncoder().encode(original)
        let root = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let providers = try #require(root["providers"] as? [[String: Any]])
        let image = try #require(root["imageProvider"] as? [String: Any])
        #expect(providers.allSatisfy { $0["allowInsecureHTTP"] == nil })
        #expect(image["allowInsecureHTTP"] == nil)
        #expect(try JSONDecoder().decode(AppSettings.self, from: encoded) == original)
    }

    /// Earlier saved true/false flags are ignored without changing effective profiles or invalidating their URLs.
    @Test func legacyHTTPFlagsAreIgnoredWhenLoadingSettings() throws {
        let original = LocalProviderPresets.settings
        let encoded = try JSONEncoder().encode(original)
        for legacyFlag in [false, true] {
            var root = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
            var providers = try #require(root["providers"] as? [[String: Any]])
            var image = try #require(root["imageProvider"] as? [String: Any])
            providers[0]["allowInsecureHTTP"] = legacyFlag
            image["allowInsecureHTTP"] = legacyFlag
            root["providers"] = providers
            root["imageProvider"] = image
            let legacyData = try JSONSerialization.data(withJSONObject: root)
            let restored = try JSONDecoder().decode(AppSettings.self, from: legacyData)
            #expect(restored == original)
            let saved = try JSONEncoder().encode(restored)
            #expect(!String(decoding: saved, as: UTF8.self).contains("allowInsecureHTTP"))
        }
    }

    /// Both production request builders accept an explicitly configured remote HTTP endpoint with its path prefix.
    @Test func configuredRemoteHTTPBuildsChatAndImageRequests() throws {
        var settings = LocalProviderPresets.settings
        settings.providers[0].baseURL = "http://chat.example.invalid:8080/v1"
        settings.imageProvider?.baseURL = "http://images.example.invalid:8081"
        let provider = settings.providers[0]
        let model = try #require(provider.selectedModelID)
        let chat = Chat(id: UUID(), title: "Synthetic HTTP test", manuallyNamed: true,
            providerID: provider.id, modelID: model, systemOverride: nil,
            messages: [Message(id: UUID(), role: .user, parts: [.answer("Synthetic request")],
                state: .completed, imagePrompt: nil, requestSnapshot: nil, attachments: [])],
            draft: ComposerState(text: "", attachments: [], rejections: []))
        let chatRequest = try RequestBuilder().buildChatRequest(chat: chat, provider: provider, settings: settings)
        #expect(chatRequest.baseURL.absoluteString == "http://chat.example.invalid:8080/v1")
        #expect(chatRequest.operationPath == "chat/completions")
        let imageProvider = try #require(settings.imageProvider)
        let imageRequest = try RequestBuilder().buildImageRequest(chatID: chat.id,
            prompt: "A synthetic circle", size: nil, imageProvider: imageProvider, settings: settings)
        #expect(imageRequest.baseURL.absoluteString == "http://images.example.invalid:8081")
        #expect(imageRequest.operationPath == "sdapi/v1/txt2img")
    }
}
