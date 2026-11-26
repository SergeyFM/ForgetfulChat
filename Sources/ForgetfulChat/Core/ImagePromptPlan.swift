// ImagePromptPlan.swift — validates bounded LLM image-prompt preparation without model calls, files or fallback generation.
import Foundation

/// Validates one shared prompt or an exact-count list of different scene prompts before any image is admitted.
enum ImagePromptPlan {
    static let maximumPromptBytes = 64 * 1024
    static let maximumAnswerBytes = 1024 * 1024

    /// Repeats a shared nonempty prompt, or accepts only an exact-count JSON string array for different scenes.
    /// Optional surrounding JSON code fences are accepted; malformed, partial, duplicate or oversized plans fail atomically.
    static func parse(answer: String, count: Int, distinct: Bool) throws -> [String] {
        guard (1...ContextualImageRequest.maximumCount).contains(count) else { throw ImagePromptPlanError.invalidCount }
        guard answer.utf8.count <= maximumAnswerBytes else { throw ImagePromptPlanError.tooLarge }
        let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ImagePromptPlanError.emptyPrompt }
        if !distinct {
            guard trimmed.utf8.count <= maximumPromptBytes else { throw ImagePromptPlanError.tooLarge }
            return Array(repeating: trimmed, count: count)
        }
        let json = try removingJSONFence(trimmed, count: count)
        let decoded: Any
        do { decoded = try JSONSerialization.jsonObject(with: Data(json.utf8)) }
        catch { throw ImagePromptPlanError.invalidDistinctPlan(count) }
        guard let strings = decoded as? [String], strings.count == count else {
            throw ImagePromptPlanError.invalidDistinctPlan(count)
        }
        let prompts = strings.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard prompts.allSatisfy({ !$0.isEmpty }) else { throw ImagePromptPlanError.invalidDistinctPlan(count) }
        guard prompts.allSatisfy({ $0.utf8.count <= maximumPromptBytes }) else { throw ImagePromptPlanError.tooLarge }
        guard Set(prompts.map { $0.lowercased() }).count == count else {
            throw ImagePromptPlanError.invalidDistinctPlan(count)
        }
        return prompts
    }

    /// Removes only a complete optional JSON fence, never extracts an array from surrounding model commentary.
    private static func removingJSONFence(_ answer: String, count: Int) throws -> String {
        guard answer.hasPrefix("```") else { return answer }
        guard let newline = answer.firstIndex(of: "\n"), answer.hasSuffix("```") else {
            throw ImagePromptPlanError.invalidDistinctPlan(count)
        }
        let opening = answer[..<newline].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard opening == "```" || opening == "```json" else { throw ImagePromptPlanError.invalidDistinctPlan(count) }
        let body = answer[answer.index(after: newline)...].dropLast(3)
        return body.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Gives bounded actionable plan failures without echoing model output, credentials or live chat text.
enum ImagePromptPlanError: LocalizedError, Equatable {
    case invalidCount
    case emptyPrompt
    case tooLarge
    case invalidDistinctPlan(Int)

    /// Explains why no image request was started from an invalid prepared plan.
    var errorDescription: String? {
        switch self {
        case .invalidCount: "Request between 1 and \(ContextualImageRequest.maximumCount) images at a time."
        case .emptyPrompt: "The model returned no image prompt. Try preparing the image request again."
        case .tooLarge: "The prepared image prompts exceed the safe text limit. Ask for shorter prompts."
        case .invalidDistinctPlan(let count):
            "The model did not return \(count) different image prompts as a JSON array. Review the image instructions for different scenes and try again."
        }
    }
}
