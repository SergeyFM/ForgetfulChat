// ImageToolCallAccumulator.swift — bounded assembly of the one advertised image tool from Chat Completions SSE.
// RequestCoordinator owns its lifetime; only a successful, fully assembled call can reach the chat store.
import Foundation

/// Accumulates indexed function fragments without treating tool arguments as visible assistant text.
struct ImageToolCallAccumulator {
    static let maximumArgumentsBytes = 1024 * 1024
    private var identifier = ""
    private var name = ""
    private var arguments = ""
    private(set) var hasCall = false

    /// Accepts only the app-owned function when the captured request actually advertised that tool.
    static func isAdvertised(in body: [String: JSONValue]) -> Bool {
        guard case .array(let tools)? = body["tools"] else { return false }
        return tools.contains { tool in
            guard case .object(let fields) = tool,
                  case .string("function")? = fields["type"],
                  case .object(let function)? = fields["function"],
                  case .string("generate_images")? = function["name"] else { return false }
            return true
        }
    }

    /// Joins arbitrary function-name, identifier and argument fragments, rejecting additional calls and invalid types.
    mutating func append(_ value: JSONValue) throws {
        guard case .array(let calls) = value else { throw ImageToolCallError.invalid }
        var seenIndex = false
        for call in calls {
            guard !seenIndex, case .object(let fields) = call,
                  case .number(let index)? = fields["index"], index == 0 else {
                throw ImageToolCallError.invalid
            }
            seenIndex = true
            if let type = fields["type"], type != .string("function") { throw ImageToolCallError.invalid }
            if let id = fields["id"] {
                guard case .string(let fragment) = id else { throw ImageToolCallError.invalid }
                try Self.append(fragment, to: &identifier, limit: 512)
            }
            if let function = fields["function"] {
                guard case .object(let parts) = function else { throw ImageToolCallError.invalid }
                if let value = parts["name"] {
                    guard case .string(let fragment) = value else { throw ImageToolCallError.invalid }
                    try Self.append(fragment, to: &name, limit: 128)
                }
                if let value = parts["arguments"] {
                    guard case .string(let fragment) = value else { throw ImageToolCallError.invalid }
                    try Self.append(fragment, to: &arguments, limit: Self.maximumArgumentsBytes)
                }
            }
            hasCall = true
        }
    }

    /// Returns a complete JSON object only for the expected function and a successful tool-call terminal.
    func completedArguments(finishReason: String?) throws -> String {
        guard hasCall, finishReason == "tool_calls", name == "generate_images", !identifier.isEmpty,
              !arguments.isEmpty,
              (try? JsonHelpers.decodeObject(data: Data(arguments.utf8), maxDepth: 16)) != nil else {
            throw ImageToolCallError.invalid
        }
        return arguments
    }

    /// Checks UTF-8 capacity before appending, so fragmented untrusted output cannot exceed retained limits.
    private static func append(_ fragment: String, to value: inout String, limit: Int) throws {
        guard fragment.utf8.count <= limit - value.utf8.count else { throw ImageToolCallError.tooLarge }
        value.append(fragment)
    }
}

/// Stable internal categories for invalid or oversized tool data; provider output never becomes an error message.
enum ImageToolCallError: Error {
    case invalid
    case tooLarge
}
