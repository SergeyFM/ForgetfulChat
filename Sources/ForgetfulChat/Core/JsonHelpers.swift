// JsonHelpers.swift — bounded, sanitized JSON utilities shared by the
// serializer, parser and services. No personal data ever appears in logs.
import Foundation
import CoreFoundation

enum JsonHelpers {
    /// Decodes a JSON object with byte and depth limits.
    /// Returns nil when valid but not an object.
    static func decodeObjectLimiting(_ raw: String,
                                     maxBytes: Int,
                                     maxDepth: Int) throws -> [String: JSONValue]? {
        let data = Data(raw.utf8)
        guard data.count <= maxBytes else {
            throw ErrorCode.oversized
        }
        return try decodeObject(data: data, maxDepth: maxDepth)
    }

    static func decodeObject(data: Data, maxDepth: Int = 32) throws -> [String: JSONValue]? {
        let value = try decodeValue(from: data, depth: 0, maxDepth: maxDepth)
        if case .object(let o) = value { return o }
        return nil
    }

    enum ErrorCode: LocalizedError, Error {
        case oversized
        case badJSON
        case tooDeep
        var description: String {
            switch self {
            case .oversized: "too large"
            case .badJSON: "invalid JSON"
            case .tooDeep: "object nested too deeply"
            }
        }
        var errorDescription: String? { description }
    }

    /// Decodes into JSONValue while enforcing a depth limit. JSONSerialization
    /// allows arbitrary depth, so we walk with a bounded recursion.
    static func decodeValue(from data: Data, depth: Int, maxDepth: Int) throws -> JSONValue {
        guard depth <= maxDepth else { throw ErrorCode.tooDeep }
        let any: Any
        do {
            any = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            throw ErrorCode.badJSON
        }
        return try convert(any, depth: depth, maxDepth: maxDepth)
    }

    private static func convert(_ any: Any, depth: Int, maxDepth: Int) throws -> JSONValue {
        guard depth <= maxDepth else { throw ErrorCode.tooDeep }
        switch any {
        case is NSNull: return .null
        case let s as String: return .string(s)
        case let n as NSNumber:
            // Foundation bridges numeric 0/1 to Bool as well: inspect CF type.
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return .bool(n.boolValue) }
            return .number(n.doubleValue)
        case let a as [Any]:
            var out: [JSONValue] = []
            out.reserveCapacity(a.count)
            for element in a { out.append(try convert(element, depth: depth + 1, maxDepth: maxDepth)) }
            return .array(out)
        case let o as [String: Any]:
            var out: [String: JSONValue] = [:]
            for (k, v) in o { out[k] = try convert(v, depth: depth + 1, maxDepth: maxDepth) }
            return .object(out)
        default:
            throw ErrorCode.badJSON
        }
    }

    /// Serializes to data with stable, insertion-preserving-enough ordering.
    static func data(from value: JSONValue) throws -> Data {
        let any = try anyValue(from: value)
        let opts: JSONSerialization.WritingOptions = [.sortedKeys, .fragmentsAllowed]
        let data = try JSONSerialization.data(withJSONObject: any, options: opts)
        return data
    }

    static func anyValue(from value: JSONValue) throws -> Any {
        switch value {
        case .string(let s): return s
        case .number(let d):
            guard d.isFinite else { throw ErrorCode.badJSON }
            if d == d.rounded() && abs(d) < 9.007199254740992e15 {
                return NSNumber(value: Int64(d))
            }
            return d
        case .bool(let b): return b
        case .null: return NSNull()
        case .array(let a): return try a.map(anyValue(from:))
        case .object(let o): return try o.mapValues(anyValue(from:))
        }
    }

    /// Reads a value at a dotted path (e.g. "error.message"), depth ≤ 8.
    static func value(at path: String, in root: [String: JSONValue]) -> JSONValue? {
        let comps = path.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard !comps.isEmpty, !comps.contains(""), comps.count <= Limits.extraJSONMaxDepth else { return nil }
        var current: JSONValue? = .object(root)
        for (i, c) in comps.enumerated() {
            guard case .object(let o)? = current else { return nil }
            let next = o[c]
            if i == comps.count - 1 { return next }
            current = next
        }
        return nil
    }

    static func string(at path: String, in root: [String: JSONValue]) -> String? {
        guard case .string(let s)? = value(at: path, in: root) else { return nil }
        return s
    }

    /// Finds the first plausible error message in a non-2xx body:
    /// error.message, message, error, detail — bounded read.
    static func extractErrorMessage(from body: Data) -> String? {
        guard !body.isEmpty, body.count <= Limits.errorBodyReadMaxBytes else {
            // Oversized: read only the beginning for a message probe.
            let prefix = body.prefix(Limits.errorBodyReadMaxBytes)
            if let s = try? decodeObject(data: Data(prefix)) { return probe(s) }
            return nil
        }
        guard let root = try? decodeObject(data: body) else {
            // Non-JSON body (e.g. HTML): no structured message.
            return nil
        }
        return probe(root)
    }

    private static func probe(_ root: [String: JSONValue]) -> String? {
        if case .object(let e)? = root["error"] {
            if case .string(let s)? = e["message"] { return s }
        }
        if case .string(let s)? = root["message"] { return s }
        if case .string(let s)? = root["error"] { return s }
        if case .string(let s)? = root["detail"] { return s }
        return nil
    }

    // MARK: - Base64 (size-checked before allocation)

    static func base64PayloadLength(_ input: String) -> Int {
        let cleaned = input.replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\t", with: "")
        guard cleaned.count % 4 == 0 else { return cleaned.count / 4 * 3 + 1 }
        var count = cleaned.count / 4 * 3
        if cleaned.hasSuffix("==") { count -= 2 }
        else if cleaned.hasSuffix("=") { count -= 1 }
        return max(0, count)
    }

    /// Decodes after stripping ASCII whitespace; enforces max output bytes
    /// BEFORE allocating the result.
    static func base64Decode(_ input: String, maxBytes: Int) throws -> Data {
        let expected = base64PayloadLength(input)
        guard expected <= maxBytes else { throw DataURLError.oversized(maxBytes) }
        let cleaned = input.replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\t", with: "")
        guard let data = Data(base64Encoded: cleaned, options: []),
              data.count <= maxBytes else {
            throw DataURLError.invalid
        }
        return data
    }

    enum DataURLError: LocalizedError, Sendable {
        case oversized(Int), invalid, badMime
        var errorDescription: String? {
            switch self {
            case .oversized(let n): "Decoded data exceeds \(n / (1024 * 1024)) MiB."
            case .invalid: "Invalid base64 data."
            case .badMime: "Unsupported data URI media type."
            }
        }
    }

    struct DataURI: Sendable {
        let mime: String
        let data: Data
    }

    /// Parses `data:<mime>;base64,<payload>` with a bounded decode.
    static func parseDataURI(_ s: String, maxBytes: Int) throws -> DataURI {
        guard s.hasPrefix("data:") else { throw DataURLError.badMime }
        let rest = String(s.dropFirst(5))
        guard let comma = rest.firstIndex(of: ",") else { throw DataURLError.badMime }
        let head = rest[rest.startIndex..<comma]
        let payload = rest[rest.index(after: comma)...]
        let params = head.split(separator: ";").map(String.init)
        guard let mime = params.first, !mime.isEmpty, mime.contains("/"),
              !mime.contains(where: { $0.isWhitespace }) else {
            throw DataURLError.badMime
        }
        guard params.contains(where: { $0.lowercased() == "base64" }) else {
            throw DataURLError.badMime
        }
        let data = try base64Decode(String(payload), maxBytes: maxBytes)
        return DataURI(mime: mime, data: data)
    }
}
