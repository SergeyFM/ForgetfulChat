// ImageActionSettingsTests.swift — compatible persistence and validation of visible model-directed image-action settings.
import Foundation
import CryptoKit
import Testing
@testable import ForgetfulChat

/// Checks provider protocol choices and editable action instructions without contacting a model or writing settings.
struct ImageActionSettingsTests {
    /// Previously shipped English-only defaults, including the 16-image policy, upgrade on read without changing provider text.
    @Test func englishOnlyBuiltInsUpgradeToUserLanguage() throws {
        let digest = SHA256.hash(data: Data(AppSettings.legacyEnglishImageActionInstructions.utf8))
            .map { String(format: "%02x", $0) }.joined()
        // Fingerprint captured from the shipped December 5.1 settings example, not reconstructed test text.
        #expect(digest == "b8f6f50e8f2dba9106babbc9c5ef1cc83fa9aa65a40d0dfc4c27e6e75e85a780")
        for count in [16, 99] {
            var old = LocalProviderPresets.settings
            old.providers[0].systemPrompt = "Сохрани мою инструкцию."
            old.imagePromptInstructions = AppSettings.legacyEnglishImagePromptInstructions
            old.imageVariationInstructions = AppSettings.legacyEnglishImageVariationInstructions
            old.imageActionInstructions = AppSettings.legacyEnglishImageActionInstructions.replacingOccurrences(of: "99", with: String(count))
            let restored = try SettingsTransfer.decode(SettingsTransfer.encode(old))
            #expect(restored.imagePromptInstructions == AppSettings.defaultImagePromptInstructions)
            #expect(restored.imageVariationInstructions == AppSettings.defaultImageVariationInstructions)
            #expect(restored.imageActionInstructions == AppSettings.defaultImageActionInstructions)
            #expect(restored.providers == old.providers)
            #expect(restored.globalSystemPrompt == old.globalSystemPrompt)
        }
    }

    /// Empty and custom instructions remain exact; merely mentioning English never triggers a rewrite.
    @Test func languageMigrationPreservesCustomInstructions() throws {
        for custom in ["", "Explain English grammar in Russian.", AppSettings.legacyEnglishImageActionInstructions + " Custom policy."] {
            var settings = AppSettings.initial
            settings.globalSystemPrompt = custom
            settings.imagePromptInstructions = custom
            settings.imageVariationInstructions = custom
            settings.imageActionInstructions = custom
            let restored = try SettingsTransfer.decode(SettingsTransfer.encode(settings))
            #expect(restored == settings)
        }
    }

    /// Older settings gain native tool calling and the visible instruction default without dropping provider configuration.
    @Test func legacySettingsDefaultActionPolicyAndProviderProtocol() throws {
        var settings = LocalProviderPresets.settings
        settings.providers[0].name = "Synthetic existing provider"
        settings.providers[0].systemPrompt = "Keep this existing instruction."
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? [String: Any])
        object.removeValue(forKey: "imageActionInstructions")
        var providers = try #require(object["providers"] as? [[String: Any]])
        for index in providers.indices { providers[index].removeValue(forKey: "imageActionMode") }
        object["providers"] = providers
        let restored = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(restored == settings)
        #expect(restored.providers[0].imageActionMode == .nativeTools)
        #expect(restored.imageActionInstructions == AppSettings.defaultImageActionInstructions)
    }

    /// Native, fallback and disabled choices survive a save/load cycle along with custom visible instructions.
    @Test func actionProtocolAndEditedPolicyRoundTrip() throws {
        for mode in ImageActionMode.allCases {
            var settings = LocalProviderPresets.settings
            settings.providers[0].imageActionMode = mode
            settings.imageActionInstructions = "Synthetic visible instruction: preserve the blue butterfly."
            let restored = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
            #expect(restored == settings)
            #expect(restored.providers[0].imageActionMode == mode)
            #expect(ConfigValidator.validateSettings(restored).isEmpty)
        }
    }

    /// A misspelled persisted protocol is invalid rather than silently enabling model actions.
    @Test func unknownActionProtocolIsRejected() throws {
        let provider = LocalProviderPresets.chat
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(provider)) as? [String: Any])
        object["imageActionMode"] = "unknown-provider-protocol"
        let bytes = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(ProviderConfig.self, from: bytes) }
    }

    /// Editable action instructions use the same UTF-8 byte boundary as the other saved system instructions.
    @Test func actionPolicyUsesUTF8ByteLimit() {
        var settings = LocalProviderPresets.settings
        settings.imageActionInstructions = String(repeating: "é", count: Limits.extraJSONMaxBytes / 2)
        #expect(ConfigValidator.validateSettings(settings).isEmpty)
        settings.imageActionInstructions += "x"
        #expect(ConfigValidator.validateSettings(settings).contains("Image action instructions must not exceed 64 KiB."))
    }
}
