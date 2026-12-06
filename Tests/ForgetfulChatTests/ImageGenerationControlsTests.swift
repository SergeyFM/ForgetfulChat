// ImageGenerationControlsTests.swift — offline image support declarations, raw-value consistency and request snapshots.
import Foundation
import Testing
@testable import ForgetfulChat

/// Exercises supported/unsupported image controls without provider traffic or image generation.
struct ImageGenerationControlsTests {
    /// Builds the actual request body using the selected synthetic profile.
    private func body(_ provider: ImageProviderConfig) throws -> [String: JSONValue] {
        var settings = AppSettings.initial
        settings.imageProvider = provider
        return try RequestBuilder().buildImageRequest(chatID: UUID(), prompt: "Synthetic scene", size: nil,
            imageProvider: provider, settings: settings).body
    }

    /// Generic APIs hide unknown controls; explicit declarations and existing raw values preserve exact key spelling.
    @Test func explicitSupportAndRawValuesShareOneSource() throws {
        var provider = ImageProviderConfig(baseURL: "https://image.synthetic.invalid/v1")
        provider.modelID = "synthetic-image"
        #expect(provider.resolvedGenerationControls == ImageGenerationControls())
        #expect(provider.guidanceValue == nil && provider.samplingStepsValue == nil)
        provider.extraJSON = #"{"guidance_scale":40,"steps":"auto"}"#
        #expect(provider.resolvedGenerationControls == ImageGenerationControls())
        #expect(provider.generationControlIssues.isEmpty)
        #expect(try body(provider)["guidance_scale"] == .number(40))
        provider.extraJSON = #"{"unrelated":true,"num_inference_steps":9}"#
        #expect(provider.resolvedGenerationControls.stepsKey == "num_inference_steps")
        try provider.setGenerationKey("guidance_scale", guidance: true)
        try provider.setGenerationValue(3.5, guidance: true)
        try provider.setGenerationValue(12, guidance: false)
        let snapshot = try body(provider)
        #expect(snapshot["guidance_scale"] == .number(3.5))
        #expect(snapshot["num_inference_steps"] == .number(12))
        #expect(snapshot["unrelated"] == .bool(true))
        try provider.setGenerationValue(20, guidance: false)
        #expect(snapshot["num_inference_steps"] == .number(12))
        #expect(try body(provider)["num_inference_steps"] == .number(20))
        try provider.setGenerationKey(nil, guidance: true)
        #expect(provider.guidanceValue == nil)
        #expect(try body(provider)["guidance_scale"] == nil)
        let restored = try JSONDecoder().decode(ImageProviderConfig.self, from: JSONEncoder().encode(provider))
        #expect(restored == provider)
    }

    /// Legacy SD preserves its25-step request and7 guidance display; other providers do not inherit invented defaults.
    @Test func nativeDefaultsAndLegacyDecoding() throws {
        var provider = LocalProviderPresets.image
        #expect(provider.guidanceValue == 7)
        #expect(provider.samplingStepsValue == 25)
        #expect(try body(provider)["steps"] == .number(25))
        #expect(try body(provider)["cfg_scale"] == .number(7))
        try provider.setGenerationValue(4, guidance: true)
        try provider.setGenerationValue(30, guidance: false)
        #expect(try body(provider)["cfg_scale"] == .number(4))
        #expect(try body(provider)["steps"] == .number(30))
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(provider)) as? [String: Any])
        object.removeValue(forKey: "generationControls")
        let legacy = try JSONDecoder().decode(ImageProviderConfig.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(legacy.guidanceValue == 4 && legacy.samplingStepsValue == 30)
        var unknown = ImageProviderConfig()
        unknown.generationControls = .init(guidanceKey: "guidance_scale", stepsKey: "steps")
        #expect(unknown.guidanceValue == nil && unknown.samplingStepsValue == nil)
        #expect(!unknown.generationControlIssues.isEmpty)
    }

    /// Invalid numeric text and unsupported wire keys cannot be persisted or admitted; unrelated raw fields survive edits.
    @Test func invalidValuesAndUnsupportedKeysAreRejected() throws {
        var provider = LocalProviderPresets.image
        try provider.setGenerationText("12.5", guidance: false)
        #expect(!provider.generationControlIssues.isEmpty)
        #expect(throws: RequestBuildError.self) { try body(provider) }
        try provider.setGenerationText("not a number", guidance: false)
        #expect(!provider.generationControlIssues.isEmpty)
        try provider.setGenerationText("101", guidance: false)
        #expect(!provider.generationControlIssues.isEmpty)
        provider.extraJSON = "{}"
        provider.generationControls = .init(guidanceKey: "prompt")
        #expect(!provider.generationControlIssues.isEmpty)
        #expect(throws: RequestBuildError.self) { try body(provider) }
        provider.extraJSON = "{invalid"
        #expect(throws: (any Error).self) { try provider.setGenerationValue(7, guidance: true) }
        #expect(provider.extraJSON == "{invalid")
    }
}
