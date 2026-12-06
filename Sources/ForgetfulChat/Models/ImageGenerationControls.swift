// ImageGenerationControls.swift — explicit image parameter support shared by Settings, chat and request snapshots.
// Values live in the existing additional JSON object so there is one wire source of truth.
import Foundation

/// Declares verified provider/model support; absent keys hide controls without inventing image capabilities.
public struct ImageGenerationControls: Codable, Hashable, Sendable {
    public var guidanceKey: String?
    public var stepsKey: String?

    /// Creates an explicit support declaration; nil means the corresponding control is unavailable.
    public init(guidanceKey: String? = nil, stepsKey: String? = nil) {
        self.guidanceKey = guidanceKey
        self.stepsKey = stepsKey
    }
}

extension ImageProviderConfig {
    /// Parses bounded raw parameters, rejecting malformed or non-object JSON instead of overwriting it.
    private func decodedGenerationExtras() throws -> [String: JSONValue] {
        if extraJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [:] }
        guard let object = try JsonHelpers.decodeObjectLimiting(extraJSON, maxBytes: Limits.extraJSONMaxBytes,
                                                               maxDepth: Limits.extraJSONMaxDepth) else {
            throw RequestBuildError.invalidSettings
        }
        return object
    }

    /// Reads existing parameters for display only; validation separately reports malformed raw input.
    private var generationExtras: [String: JSONValue] { (try? decodedGenerationExtras()) ?? [:] }

    /// Returns editable numeric or invalid string text without exposing the internal JSON representation to the UI.
    public func generationText(guidance: Bool) -> String {
        let key = guidance ? resolvedGenerationControls.guidanceKey : resolvedGenerationControls.stepsKey
        if let key, case .string(let raw)? = generationExtras[key] { return raw }
        return guidance ? guidanceValue.map { String($0) } ?? "" : samplingStepsValue.map(String.init) ?? ""
    }

    /// Uses an explicit declaration, native SD support, or existing manually configured parameter keys; never a model-name guess.
    public var resolvedGenerationControls: ImageGenerationControls {
        if let generationControls { return generationControls }
        if apiFormat == .stableDiffusion { return .init(guidanceKey: "cfg_scale", stepsKey: "steps") }
        let extras = generationExtras
        // Preserve arbitrary legacy extension values rather than imposing new control bounds on undeclared capabilities.
        return .init(guidanceKey: ["cfg_scale", "guidance_scale", "guidance"].first {
            if case .number(let value)? = extras[$0] { return value.isFinite && (0...30).contains(value) }
            return false
        }, stepsKey: ["steps", "num_inference_steps"].first {
            if case .number(let value)? = extras[$0] { return value.isFinite && (1...1000).contains(value) && value.rounded() == value }
            return false
        })
    }

    /// Returns the configured value or the native SD default; an unavailable control has no value.
    public var guidanceValue: Double? {
        guard let key = resolvedGenerationControls.guidanceKey else { return nil }
        if case .number(let value)? = generationExtras[key] { return value }
        return apiFormat == .stableDiffusion ? 7 : nil
    }

    /// Bounds sampling work consistently with the native SD contract and the generic image extension.
    public var maximumSamplingSteps: Int { apiFormat == .stableDiffusion ? 100 : (apiFormat == .mflux ? 200 : 1000) }

    /// Returns configured steps or the native SD request default without guessing other provider defaults.
    public var samplingStepsValue: Int? {
        guard let key = resolvedGenerationControls.stepsKey else { return nil }
        if case .number(let value)? = generationExtras[key], value.isFinite, (1...Double(maximumSamplingSteps)).contains(value), value.rounded() == value { return Int(value) }
        return apiFormat == .stableDiffusion ? 25 : nil
    }

    /// Validates declared wire names and actual values before editing, persistence or request admission.
    public var generationControlIssues: [String] {
        let controls = resolvedGenerationControls
        var issues: [String] = []
        if let key = controls.guidanceKey {
            if !["cfg_scale", "guidance_scale", "guidance"].contains(key) || (apiFormat == .stableDiffusion && key != "cfg_scale") || (apiFormat == .mflux && key != "guidance") {
                issues.append("Choose a supported guidance parameter key for this image API.")
            }
            if let raw = generationExtras[key] {
                if case .number(let value) = raw, value.isFinite, (0...30).contains(value) {} else {
                    issues.append("Image guidance must be a number from 0 through 30.")
                }
            } else if apiFormat != .stableDiffusion { issues.append("Set a verified guidance value in image settings.") }
        }
        if let key = controls.stepsKey {
            if !["steps", "num_inference_steps"].contains(key) || (apiFormat != .openAI && key != "steps") {
                issues.append("Choose a supported sampling steps parameter key for this image API.")
            }
            if let raw = generationExtras[key] {
                if case .number(let value) = raw, value.isFinite, (1...Double(maximumSamplingSteps)).contains(value), value.rounded() == value {} else {
                    issues.append("Image sampling steps must be an integer from 1 through \(maximumSamplingSteps).")
                }
            } else if apiFormat != .stableDiffusion { issues.append("Set a verified sampling steps value in image settings.") }
        }
        return issues
    }

    /// Changes a declared support key, removing its old raw value and supplying an editable initial value for a newly enabled control.
    public mutating func setGenerationKey(_ key: String?, guidance: Bool) throws {
        var controls = resolvedGenerationControls
        let previous = guidance ? controls.guidanceKey : controls.stepsKey
        var extras = try decodedGenerationExtras()
        if previous != key, let previous { extras.removeValue(forKey: previous) }
        if guidance { controls.guidanceKey = key } else { controls.stepsKey = key }
        if let key, extras[key] == nil { extras[key] = .number(guidance ? (apiFormat == .stableDiffusion ? 7 : 1) : 25) }
        generationControls = controls
        extraJSON = String(decoding: try JsonHelpers.data(from: .object(extras)), as: UTF8.self)
    }

    /// Keeps malformed numeric input in the draft JSON so ordinary validation blocks Save instead of silently retaining an old value.
    public mutating func setGenerationText(_ text: String, guidance: Bool) throws {
        guard let key = guidance ? resolvedGenerationControls.guidanceKey : resolvedGenerationControls.stepsKey else { return }
        var extras = try decodedGenerationExtras()
        if let value = Double(text), value.isFinite { extras[key] = .number(value) }
        else { extras[key] = .string(text) }
        extraJSON = String(decoding: try JsonHelpers.data(from: .object(extras)), as: UTF8.self)
    }

    /// Updates one declared numeric value while preserving all unrelated raw JSON fields; throws for invalid names or values.
    public mutating func setGenerationValue(_ value: Double, guidance: Bool) throws {
        let controls = resolvedGenerationControls
        guard let key = guidance ? controls.guidanceKey : controls.stepsKey,
              value.isFinite, guidance ? (0...30).contains(value) : ((1...Double(maximumSamplingSteps)).contains(value) && value.rounded() == value) else {
            throw RequestBuildError.invalidSettings
        }
        var extras = generationExtras
        // Never replace malformed manual JSON with an empty object.
        if !extraJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            extras = try decodedGenerationExtras()
        }
        extras[key] = .number(value)
        extraJSON = String(decoding: try JsonHelpers.data(from: .object(extras)), as: UTF8.self)
    }
}
