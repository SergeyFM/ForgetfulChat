// ThinkingSettings.swift — shared thinking choices and explicit Chat Completions wire adapters.
// Capability declarations live in settings; resolving them never contacts a provider.
import Foundation

/// A user-facing effort choice independent of the provider's spelling or enable/disable switch.
public struct ThinkingLevel: RawRepresentable, Codable, CaseIterable, Hashable, Sendable {
    public let rawValue: String
    /// Preserves native names, including custom API/manual levels; semantic validation happens before Save or dispatch.
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let off = Self(rawValue: "off")
    public static let on = Self(rawValue: "on")
    public static let minimal = Self(rawValue: "minimal")
    public static let low = Self(rawValue: "low")
    public static let medium = Self(rawValue: "medium")
    public static let high = Self(rawValue: "high")
    public static let xhigh = Self(rawValue: "xhigh")
    public static let max = Self(rawValue: "max")
    public static let ultra = Self(rawValue: "ultra")
    /// Legacy common constants remain source-compatible; editors never offer this as a capability catalog.
    public static let allCases: [Self] = [.off, .on, .minimal, .low, .medium, .high, .xhigh, .max, .ultra]
    public var label: String { rawValue }
    /// Decodes the original settings string representation without changing native spelling.
    public init(from decoder: Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    /// Keeps exported settings compatible with the prior string-array format.
    public func encode(to encoder: Encoder) throws { var value = encoder.singleValueContainer(); try value.encode(rawValue) }
}

/// Selects an explicitly supported wire format; Automatic uses discovery metadata without guessing from model names.
public enum ThinkingFormat: String, Codable, CaseIterable, Sendable {
    case automatic, unsupported, reasoningEffort, reasoningEffortWithSwitch, chatTemplate, enableThinking

    /// Describes the configuration choice without implying that every server implements it.
    public var label: String {
        switch self {
        case .automatic: "Automatic"
        case .unsupported: "Unavailable"
        case .reasoningEffort: "Reasoning effort"
        case .reasoningEffortWithSwitch: "Reasoning effort + thinking switch"
        case .chatTemplate: "Thinking switch (chat template)"
        case .enableThinking: "Thinking switch (top level)"
        }
    }
}

/// A provider/model declaration of native levels and defaults; an unset choice resolves to a concrete requested value.
public struct ThinkingSettings: Codable, Hashable, Sendable {
    public var format: ThinkingFormat
    public var levels: [ThinkingLevel]
    public var level: ThinkingLevel?
    /// Model/server default used when no explicit saved level or raw parameter selects one.
    public var defaultLevel: ThinkingLevel?

    /// Creates an automatic declaration or an explicit server capability description.
    public init(format: ThinkingFormat = .automatic, levels: [ThinkingLevel] = [], level: ThinkingLevel? = nil, defaultLevel: ThinkingLevel? = nil) {
        self.format = format
        self.levels = levels
        self.level = level
        self.defaultLevel = defaultLevel
    }

    /// Automatic means provider metadata, never a guessed catalog derived from the model's name.
    public func resolved(modelID: String) -> Self {
        format == .automatic ? Self(format: .unsupported) : self
    }

    /// Validates declarations and saved choices before either rendering or request admission.
    public var validationIssues: [String] {
        var issues: [String] = []
        if levels.count > 32 || levels.contains(where: { $0.rawValue.utf8.count > 64 || ($0.rawValue.isEmpty || $0.rawValue != $0.rawValue.trimmingCharacters(in: .whitespacesAndNewlines)) || $0.rawValue.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) }) {
            issues.append("Use at most 32 nonempty thinking level names, up to 64 UTF-8 bytes each, without control characters.")
        }
        if Set(levels).count != levels.count { issues.append("Thinking levels must be unique.") }
        if format == .chatTemplate || format == .enableThinking {
            if levels.isEmpty || levels.contains(where: { $0 != .off && $0 != .on }) {
                issues.append("Thinking switches support only Off and On.")
            }
        }
        if (format == .reasoningEffort || format == .reasoningEffortWithSwitch) && (levels.isEmpty || levels.contains(.on)) {
            issues.append("Reasoning effort requires supported effort levels, without On.")
        }
        if let level, format == .unsupported || (format != .automatic && !levels.contains(level)) {
            issues.append("The saved thinking level is unavailable for this model.")
        }
        if let defaultLevel, format != .automatic && !levels.contains(defaultLevel) {
            issues.append("The model default thinking level must be supported.")
        }
        return issues
    }

    /// The actual value shown in chat and serialized on the next request; never a generic Default row.
    public var effectiveLevel: ThinkingLevel? {
        guard format != .unsupported, !levels.isEmpty else { return nil }
        if let level { return level }
        if let defaultLevel { return defaultLevel }
        if levels.contains(.medium) { return .medium }
        if levels.contains(.on) { return .on }
        return levels.first(where: { $0 != .off }) ?? levels.first
    }

    /// Reads existing supported raw parameters so old explicit choices remain accurately represented in the picker.
    func level(in parameters: [String: JSONValue]) -> ThinkingLevel? {
        var template: [String: JSONValue] = [:]
        if case .object(let values)? = parameters["chat_template_kwargs"] { template = values }
        if format == .chatTemplate || format == .reasoningEffortWithSwitch {
            if case .bool(false)? = template["enable_thinking"] { return .off }
        }
        if format == .enableThinking, case .bool(let enabled)? = parameters["enable_thinking"] { return enabled ? .on : .off }
        if format == .chatTemplate, case .bool(true)? = template["enable_thinking"] { return .on }
        if format == .reasoningEffort || format == .reasoningEffortWithSwitch {
            if case .string(let raw)? = parameters["reasoning_effort"] ?? template["reasoning_effort"] {
                // Preserve an explicitly declared native "none" before considering the legacy Off alias.
                let native = ThinkingLevel(rawValue: raw)
                let candidate = levels.contains(native) ? native : (raw == "none" ? ThinkingLevel.off : native)
                if levels.contains(candidate) { return candidate }
            }
        }
        return nil
    }

    /// Applies the selected level after extra JSON, preserving unrelated template kwargs and rejecting false capability claims.
    func apply(to parameters: inout [String: JSONValue]) throws {
        guard validationIssues.isEmpty else { throw RequestBuildError.invalidSettings }
        guard let level = effectiveLevel else { return }
        guard levels.contains(level) else { throw RequestBuildError.invalidSettings }
        parameters.removeValue(forKey: "reasoning_effort")
        parameters.removeValue(forKey: "enable_thinking")
        var template: [String: JSONValue] = [:]
        if let value = parameters["chat_template_kwargs"] {
            guard case .object(let object) = value else { throw RequestBuildError.invalidSettings }
            template = object
            template.removeValue(forKey: "enable_thinking")
            template.removeValue(forKey: "reasoning_effort")
            parameters["chat_template_kwargs"] = .object(template)
        }
        switch format {
        case .reasoningEffort:
            parameters["reasoning_effort"] = .string(level == .off ? "none" : level.rawValue)
        case .reasoningEffortWithSwitch:
            template["enable_thinking"] = .bool(level != .off)
            parameters["chat_template_kwargs"] = .object(template)
            if level != .off { parameters["reasoning_effort"] = .string(level.rawValue) }
        case .chatTemplate:
            template["enable_thinking"] = .bool(level != .off)
            parameters["chat_template_kwargs"] = .object(template)
        case .enableThinking:
            parameters["enable_thinking"] = .bool(level != .off)
        case .automatic, .unsupported: throw RequestBuildError.invalidSettings
        }
    }
}

extension ProviderConfig {
    /// Resolves the whole model declaration before the provider declaration, keeping UI and serializer identical.
    public func thinkingSettings(modelID: String) -> ThinkingSettings {
        let declared = modelOverrides[modelID]?.thinking ?? parameters.thinking
        let reported = models.first(where: { $0.id == modelID })?.reportedThinking
        var result: ThinkingSettings
        if let declared, declared.format != .automatic { result = declared }
        else { result = reported ?? ThinkingSettings(format: .unsupported) }
        let targets: [String] = switch result.format {
        case .reasoningEffort: ["reasoning_effort"]
        case .reasoningEffortWithSwitch: ["reasoning_effort", "chat_template_kwargs"]
        case .chatTemplate: ["chat_template_kwargs"]
        case .enableThinking: ["enable_thinking"]
        case .automatic, .unsupported: []
        }
        if targets.contains(where: { modelOverrides[modelID]?.omittedParameterNames?.contains($0) == true }) { return ThinkingSettings(format: .unsupported) }
        if result.level == nil {
            var rawParameters: [String: JSONValue] = [:]
            for raw in [parameters.extraJSON, modelOverrides[modelID]?.extraJSON ?? ""] {
                if let object = try? JsonHelpers.decodeObjectLimiting(raw, maxBytes: Limits.extraJSONMaxBytes, maxDepth: Limits.extraJSONMaxDepth) {
                    rawParameters.merge(object) { _, new in new }
                }
            }
            if let level = result.level(in: rawParameters) { result.defaultLevel = level }
        }
        return result
    }
}
