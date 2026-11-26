// Bounded byte framing: UTF-8 is decoded only after a complete line arrives.
import Foundation

enum SseToken: Sendable, Equatable {
    case event(String), comment, done
    /// Terminal failures. The caller must stop transport and retain partial text.
    case oversizeEvent, invalidUTF8
}

struct SseParser {
    private var line: [UInt8] = []
    private var dataLines: [String] = []
    private var eventBytes = 0
    private var terminated = false
    private var afterCR = false
    private var firstLine = true
    private let eventMaxBytes: Int

    init(eventMaxBytes: Int = Limits.sseEventMaxBytes) {
        self.eventMaxBytes = max(0, eventMaxBytes)
    }

    /// The wire-byte budget includes fields/comments, so unknown or unterminated
    /// lines cannot bypass the event limit. LF, CRLF and CR work across any split.
    mutating func feed(_ chunk: Data) -> [SseToken] {
        guard !terminated else { return [] }
        var tokens: [SseToken] = []
        for byte in chunk {
            if afterCR { afterCR = false; if byte == 10 { continue } }
            if byte == 10 || byte == 13 {
                guard var text = String(bytes: line, encoding: .utf8) else {
                    fail(.invalidUTF8, into: &tokens); break
                }
                if firstLine {
                    firstLine = false
                    if text.unicodeScalars.first == "\u{feff}" { text.removeFirst() }
                }
                line.removeAll(keepingCapacity: true)
                processLine(text, into: &tokens)
                afterCR = byte == 13
            } else {
                guard eventBytes < eventMaxBytes else {
                    fail(.oversizeEvent, into: &tokens); break
                }
                eventBytes += 1
                line.append(byte)
            }
            if terminated { break }
        }
        return tokens
    }

    /// Flush framing only. EOF alone does not imply successful chat completion;
    /// the request coordinator must require [DONE] or a terminal finish_reason.
    mutating func endOfStream() -> [SseToken] {
        guard !terminated else { return [] }
        var tokens: [SseToken] = []
        if String(bytes: line, encoding: .utf8) == nil { fail(.invalidUTF8, into: &tokens) }
        // Only blank-line-terminated events are dispatched. EOF cannot invent
        // an event or a successful completion out of a truncated wire payload.
        line = []; dataLines = []; eventBytes = 0
        terminated = true
        return tokens
    }

    private mutating func fail(_ token: SseToken, into tokens: inout [SseToken]) {
        tokens.append(token)
        terminated = true
        line = []; dataLines = []; eventBytes = 0
    }

    private mutating func processLine(_ text: String, into tokens: inout [SseToken]) {
        if text.isEmpty { dispatch(into: &tokens); return }
        if text.hasPrefix(":") { tokens.append(.comment); return }
        let colon = text.firstIndex(of: ":")
        let field = colon.map { String(text[..<$0]) } ?? text
        var value = colon.map { String(text[text.index(after: $0)...]) } ?? ""
        if value.hasPrefix(" ") { value.removeFirst() } // exactly one optional space
        if field == "data" { dataLines.append(value) }
    }

    private mutating func dispatch(into tokens: inout [SseToken]) {
        defer { dataLines.removeAll(keepingCapacity: true); eventBytes = 0 }
        guard !dataLines.isEmpty else { return }
        let data = dataLines.joined(separator: "\n")
        guard !data.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if data == "[DONE]" { tokens.append(.done); terminated = true }
        else { tokens.append(.event(data)) }
    }
}

struct ChoiceInfo: Sendable {
    var index: Int
    var delta: [String: JSONValue]
    var finishReason: String?
}
struct ChunkInfo: Sendable {
    var choices: [ChoiceInfo]
    var isKeepalive: Bool
}
enum ChunkDecode: Sendable {
    case ok(ChunkInfo)
    /// Both failures are terminal; callers must not silently skip them.
    case malformed, providerError
}

enum SseChunkDecoder {
    static func decode(_ data: String) -> ChunkDecode {
        guard data.utf8.count <= Limits.sseEventMaxBytes,
              let root = try? JsonHelpers.decodeObject(data: Data(data.utf8)) else { return .malformed }
        if let error = root["error"], error != .null { return .providerError }
        let keepalive = root["model"] == .string("keepalive")
        guard case .array(let items)? = root["choices"] else {
            return keepalive ? .ok(ChunkInfo(choices: [], isKeepalive: true)) : .malformed
        }
        var choices: [ChoiceInfo] = []
        for item in items {
            guard case .object(let object) = item,
                  case .number(let number)? = object["index"],
                  let index = Int(exactly: number), index >= 0 else { return .malformed }
            guard index == 0 else { continue }
            var delta: [String: JSONValue] = [:]
            if let value = object["delta"] {
                guard case .object(let fields) = value else { return .malformed }
                delta = fields
            }
            var reason: String?
            if let value = object["finish_reason"], value != .null {
                guard case .string(let text) = value else { return .malformed }
                reason = text
            }
            choices.append(ChoiceInfo(index: index, delta: delta, finishReason: reason))
        }
        return .ok(ChunkInfo(choices: choices, isKeepalive: keepalive))
    }
}
