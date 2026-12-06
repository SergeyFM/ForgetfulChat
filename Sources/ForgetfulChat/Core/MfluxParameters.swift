// MfluxParameters.swift — bounded native mfluxible settings for explicit, nonstreaming image generation.
// This adapter uses the loaded server model; it does not load models, accept input-image files or request provider-side saves.
import Foundation

/// Validates the native generation extension separately from OpenAI's image schema, which ignores steps on mfluxible.
enum MfluxParameters {
    /// Rejects unsupported controls and invalid numeric values before sending a native request.
    static func validationProblem(_ raw: String) -> String? {
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        guard let object = try? JsonHelpers.decodeObjectLimiting(raw, maxBytes: Limits.extraJSONMaxBytes,
                                                               maxDepth: Limits.extraJSONMaxDepth) else {
            return "mfluxible parameters must be a bounded JSON object."
        }
        guard Set(object.keys).isSubset(of: ["steps", "guidance", "seed", "negative_prompt"]) else {
            return "mfluxible parameters support only steps, guidance, seed and negative_prompt."
        }
        for (key, value) in object {
            switch key {
            case "steps":
                guard case .number(let n) = value, n.isFinite, (1...200).contains(n), n.rounded() == n else {
                    return "mfluxible steps must be an integer from 1 through 200."
                }
            case "guidance":
                guard case .number(let n) = value, n.isFinite, (0...30).contains(n) else {
                    return "mfluxible guidance must be a finite number from 0 through 30."
                }
            case "seed":
                guard case .number(let n) = value, n.isFinite, (-1...Double(Int32.max)).contains(n), n.rounded() == n else {
                    return "mfluxible seed must be an integer from -1 through 2147483647."
                }
            case "negative_prompt":
                guard case .string = value else { return "mfluxible negative_prompt must be text." }
            default: break
            }
        }
        return nil
    }
}
