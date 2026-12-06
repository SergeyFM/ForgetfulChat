// NativeThinkingLevelsTests.swift — explicit API/manual names, defaults, and compatible settings encoding.
import Foundation
import Testing
@testable import ForgetfulChat

/// Checks actual capability declarations rather than inferring features from a model's name.
struct NativeThinkingLevelsTests {
    /// Serializes one synthetic chat without provider access.
    private func body(_ provider: ProviderConfig) throws -> [String: JSONValue] {
        var settings = AppSettings.initial
        settings.providers = [provider]
        let chat = Chat(id: UUID(), title: "Synthetic", manuallyNamed: false, providerID: provider.id,
                        modelID: provider.selectedModelID, messages: [], draft: ComposerState(text: "", attachments: [], rejections: []))
        return try RequestBuilder().buildChatRequest(chat: chat, provider: provider, settings: settings).body
    }

    /// Supplies arbitrary native names through the same persisted metadata path used by discovery.
    private func provider() -> ProviderConfig {
        var value = LocalProviderPresets.chat
        value.models[0].reportedThinking = ThinkingSettings(format: .reasoningEffortWithSwitch,
            levels: [.off, .low, .medium, .xhigh], defaultLevel: .xhigh)
        return value
    }

    /// API names and default match each serialized request, including explicit Off.
    @Test func reportedLevelsAndActualDefault() throws {
        var value = provider()
        let id = try #require(value.selectedModelID)
        #expect(value.thinkingSettings(modelID: id).effectiveLevel == .xhigh)
        for level in [ThinkingLevel.off, .low, .medium, .xhigh] {
            value.modelOverrides[id] = ModelOverride(thinking: ThinkingSettings(format: .reasoningEffortWithSwitch,
                levels: [.off, .low, .medium, .xhigh], level: level))
            let result = try body(value)
            #expect(value.thinkingSettings(modelID: id).effectiveLevel == level)
            #expect(result["chat_template_kwargs"] == .object(["enable_thinking": .bool(level != .off)]))
            #expect(result["reasoning_effort"] == (level == .off ? nil : .string(level.rawValue)))
        }
    }

    /// Raw values are reflected accurately until an explicit saved selection supersedes them.
    @Test func rawChoicesAndManualOverrides() throws {
        var value = provider()
        let id = try #require(value.selectedModelID)
        value.parameters.extraJSON = #"{"reasoning_effort":"low"}"#
        #expect(value.thinkingSettings(modelID: id).effectiveLevel == .low)
        value.modelOverrides[id] = ModelOverride(extraJSON: #"{"reasoning_effort":"medium"}"#)
        #expect(value.thinkingSettings(modelID: id).effectiveLevel == .medium)
        value.modelOverrides[id]?.thinking = ThinkingSettings(format: .chatTemplate, levels: [.off, .on], level: .off)
        #expect(value.thinkingSettings(modelID: id).effectiveLevel == .off)
        #expect(try body(value)["reasoning_effort"] == nil)
    }

    /// Native none can mean minimal effort rather than Off and must survive raw-parameter resolution.
    @Test func nativeNoneIsPreservedBeforeLegacyOffAlias() throws {
        var value = provider()
        let id = try #require(value.selectedModelID)
        let nativeNone = ThinkingLevel(rawValue: "none")
        value.models[0].reportedThinking = ThinkingSettings(format: .reasoningEffort,
            levels: [nativeNone, .high], defaultLevel: .high)
        value.parameters.extraJSON = #"{"reasoning_effort":"none"}"#
        #expect(value.thinkingSettings(modelID: id).effectiveLevel == nativeNone)
        #expect(try body(value)["reasoning_effort"] == .string("none"))
        value.models[0].reportedThinking = ThinkingSettings(format: .reasoningEffort,
            levels: [.off, .high], defaultLevel: .high)
        #expect(value.thinkingSettings(modelID: id).effectiveLevel == .off)
        #expect(try body(value)["reasoning_effort"] == .string("none"))
    }

    /// Legacy explicit binary declarations remain authoritative and never gain unreported effort levels.
    @Test func legacyBinarySettingsRemainManual() throws {
        var value = provider()
        let id = try #require(value.selectedModelID)
        for selected in [ThinkingLevel.off, .on] {
            value.parameters.thinking = ThinkingSettings(format: .chatTemplate, levels: [.off, .on], level: selected)
            #expect(value.thinkingSettings(modelID: id).levels == [.off, .on])
            #expect(value.thinkingSettings(modelID: id).effectiveLevel == selected)
            #expect(try body(value)["reasoning_effort"] == nil)
        }
    }

    /// Missing metadata cannot produce guessed controls, even for previously recognized model names.
    @Test func noModelNameHeuristics() {
        for id in ["gpt-5", "gpt-5.1", "o3", "Qwen3-8B", "Qwen3.8-27B"] {
            #expect(ThinkingSettings().resolved(modelID: id).levels.isEmpty)
        }
    }

    /// Custom native strings survive settings reload and wire serialization; malformed names fail validation.
    @Test func customNamesRoundTripAndValidation() throws {
        var value = provider()
        let id = try #require(value.selectedModelID)
        let custom = ThinkingLevel(rawValue: "deliberate")
        value.modelOverrides[id] = ModelOverride(thinking: ThinkingSettings(format: .reasoningEffort,
            levels: [.off, custom], level: custom))
        let restored = try JSONDecoder().decode(ProviderConfig.self, from: JSONEncoder().encode(value))
        #expect(restored == value)
        #expect(try body(restored)["reasoning_effort"] == .string("deliberate"))
        for names in [[""], [" low"], ["a", "a"], [String(repeating: "x", count: 65)]] {
            #expect(!ThinkingSettings(format: .reasoningEffort, levels: names.map { ThinkingLevel(rawValue: $0) }).validationIssues.isEmpty)
        }
    }

    /// Omitting a wire control removes the picker instead of presenting a selection that cannot be sent.
    @Test func omittedThinkingControlsAreNotMisrepresented() throws {
        var value = provider()
        let id = try #require(value.selectedModelID)
        value.modelOverrides[id] = ModelOverride(omittedParameterNames: ["reasoning_effort"])
        #expect(value.thinkingSettings(modelID: id).effectiveLevel == nil)
        #expect(try body(value)["reasoning_effort"] == nil)
    }
}
