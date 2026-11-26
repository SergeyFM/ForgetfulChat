// ImageActionPlan.swift — one validated action contract shared by native image tools and structured-provider fallback.
// The app verifies explicit user dimensions before dispatch; the LLM still owns image intent and prompt interpretation.
import Foundation
import CoreFoundation

/// A completed decision containing either ordinary reply text or a bounded, ordered image batch.
enum ImageActionPlan: Equatable {
    case reply(String)
    case images([String], size: String? = nil, reply: String)
    case repeatPrevious(Int, size: String? = nil)

    /// The sole app-executable tool; every image prompt is self-contained and each execution receives a fresh seed.
    static var tool: JSONValue { tool(maximumCount: ContextualImageRequest.maximumCount) }

    /// Advertises the captured user limit rather than a stale built-in count.
    static func tool(maximumCount: Int) -> JSONValue {
        .object(["type": .string("function"), "function": .object([
            "name": .string("generate_images"),
            "description": .string("Generate the requested images through the selected image provider."),
            "parameters": .object([
                "type": .string("object"),
                "properties": .object([
                    "mode": .object(["type": .string("string"), "enum": .array([.string("same_scene"), .string("different_scenes"), .string("repeat_previous")])]),
                    "images": .object(["type": .string("array"), "minItems": .number(0), "maxItems": .number(Double(maximumCount)),
                        "items": .object(["type": .string("object"), "properties": .object([
                            "prompt": .object(["type": .string("string")])]),
                            "required": .array([.string("prompt")]), "additionalProperties": .bool(false)])]),
                    "size": .object(["type": .string("string"),
                        "description": .string("Set only when the user explicitly names width and height. Preserve those exact dimensions as WIDTHxHEIGHT; omit this field otherwise to use the configured default.")]),
                    "count": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(Double(maximumCount))]),
                    "reply": .object(["type": .string("string")])]),
                "required": .array([.string("mode"), .string("images")]), "additionalProperties": .bool(false)])])])
    }

    /// Resolves action output size from the latest user's exact dimensions, ignoring model-inferred resolutions.
    func applyingUserRequestedResolution(_ resolution: String?) -> ImageActionPlan {
        switch self {
        case .reply:
            return self
        case .images(let prompts, _, let reply):
            return .images(prompts, size: resolution, reply: reply)
        case .repeatPrevious(let count, _):
            return .repeatPrevious(count, size: resolution)
        }
    }

    /// Extracts one unambiguous WIDTHxHEIGHT pair from the latest user message, including “by” and multiplication signs.
    static func explicitlyRequestedResolution(in userText: String?) -> String? {
        guard let userText, !userText.isEmpty else { return nil }
        let pattern = "(?<![0-9])([0-9]{1,5})\\s*(?:x|×|by)\\s*([0-9]{1,5})(?![0-9])"
        guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let range = NSRange(userText.startIndex..<userText.endIndex, in: userText)
        let sizes = Set(expression.matches(in: userText, range: range).compactMap { match -> String? in
            guard match.numberOfRanges == 3,
                  let widthRange = Range(match.range(at: 1), in: userText),
                  let heightRange = Range(match.range(at: 2), in: userText) else { return nil }
            return "\(userText[widthRange])x\(userText[heightRange])"
        })
        guard sizes.count == 1 else { return nil }
        return sizes.first
    }

    /// Parses exact native-tool arguments or a complete structured fallback envelope, never searches prose for executable JSON.
    static func parse(_ text: String, nativeTool: Bool, maximumCount: Int = ContextualImageRequest.maximumCount) throws -> ImageActionPlan {
        guard (1...ContextualImageRequest.maximumCount).contains(maximumCount), text.utf8.count <= ImagePromptPlan.maximumAnswerBytes,
              let data = text.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              (try? JsonHelpers.decodeObject(data: data, maxDepth: 16)) != nil,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ImageActionPlanError.invalidPlan
        }
        if !nativeTool {
            guard let action = object["action"] as? String else { throw ImageActionPlanError.invalidPlan }
            if action == "reply" {
                guard Set(object.keys).isSubset(of: ["action", "reply"]),
                      let reply = object["reply"] as? String, !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw ImageActionPlanError.invalidPlan
                }
                return .reply(reply)
            }
            guard action == "generate_images" else { throw ImageActionPlanError.invalidPlan }
        }
        let allowed: Set<String> = nativeTool ? ["mode", "images", "count", "reply", "size"] : ["action", "mode", "images", "count", "reply", "size"]
        guard Set(object.keys).isSubset(of: allowed), let mode = object["mode"] as? String,
              ["same_scene", "different_scenes", "repeat_previous"].contains(mode),
              let images = object["images"] as? [[String: Any]],
              object["reply"] == nil || object["reply"] is String else { throw ImageActionPlanError.invalidPlan }
        let size: String?
        if let rawSize = object["size"] {
            guard let requestedSize = rawSize as? String, let dimensions = ImageDimensions(requestedSize) else {
                throw ImageActionPlanError.invalidPlan
            }
            size = dimensions.wireValue
        } else { size = nil }
        if let reply = object["reply"] as? String, reply.utf8.count > ImagePromptPlan.maximumPromptBytes { throw ImageActionPlanError.invalidPlan }
        let count: Int?
        if let raw = object["count"] {
            guard let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                  let integer = Int(exactly: number.doubleValue), (1...maximumCount).contains(integer) else {
                throw ImageActionPlanError.invalidPlan
            }
            count = integer
        } else { count = nil }
        if mode == "repeat_previous" {
            guard images.isEmpty else { throw ImageActionPlanError.invalidPlan }
            return .repeatPrevious(count ?? 1, size: size)
        }
        guard (1...maximumCount).contains(images.count), count == nil || count == images.count else {
            throw ImageActionPlanError.invalidPlan
        }
        let prompts = try images.map { image -> String in
            guard Set(image.keys) == ["prompt"], let raw = image["prompt"] as? String else { throw ImageActionPlanError.invalidPlan }
            let prompt = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !prompt.isEmpty, prompt.utf8.count <= ImagePromptPlan.maximumPromptBytes else { throw ImageActionPlanError.invalidPlan }
            return prompt
        }
        if mode == "same_scene" {
            guard prompts.allSatisfy({ $0 == prompts[0] }) else { throw ImageActionPlanError.invalidPlan }
        } else {
            guard Set(prompts.map { $0.lowercased() }).count == prompts.count else { throw ImageActionPlanError.invalidPlan }
        }
        let reply = object["reply"] as? String ?? ""
        guard reply.utf8.count <= ImagePromptPlan.maximumPromptBytes else { throw ImageActionPlanError.invalidPlan }
        return .images(prompts, size: size, reply: reply)
    }
}

/// A stable plan failure that never reflects raw provider output or private conversation text.
enum ImageActionPlanError: LocalizedError {
    case invalidPlan
    /// Explains that no images were started from an invalid model decision.
    var errorDescription: String? { "The model returned an invalid image action. No images were started. Check Image actions in provider settings and try again." }
}

extension RequestSnapshot {
    /// Replaces wire fields while preserving endpoint/auth/provenance; a repair receives a new attempt identity.
    func withActionBody(_ body: [String: JSONValue], reissue: Bool = false, imageBatchLimit: Int? = nil) -> RequestSnapshot {
        RequestSnapshot(id: reissue ? UUID() : id, chatID: chatID, opToken: reissue ? UUID() : opToken,
            providerID: providerID, modelID: modelID, baseURL: baseURL, operationPath: operationPath,
            headers: headers, body: body, thoughtProfile: thoughtProfile, timeouts: timeouts,
            createdAt: reissue ? Date() : createdAt, providerConfiguration: providerConfiguration,
            operationKind: operationKind, imageAPIFormat: imageAPIFormat,
            imageResolutionPolicy: imageResolutionPolicy, imageBatchLimit: imageBatchLimit ?? self.imageBatchLimit)
    }
}
