// One bounded streaming scanner per response attempt. Only ambiguous delimiter
// prefixes are delayed; ordinary output does not wait for a newline.
import Foundation

final class ThoughtExtractor {
    struct Outcome: Sendable {
        var thought: String?
        var answer: String?
    }
    enum ActiveSource: Sendable { case none, native, markers }
    private let mode: ThoughtMode
    private let nativePaths: [String]
    private let pairs: [(open: [Unicode.Scalar], close: [Unicode.Scalar])]
    private var openPair: Int?
    private var pending: [Unicode.Scalar] = []
    private var finished = false
    private(set) var activeSource: ActiveSource = .none
    private(set) var nativeActive = false

    // Markdown delimiters can cross feed boundaries. Long runs are counted,
    // rather than retained in an unbounded pending-line buffer.
    private var runChar: Unicode.Scalar?
    private var runCount = 0
    private var runAtLineStart = false
    private var inlineTicks: Int?
    private var fenceChar: Unicode.Scalar?
    private var fenceLength = 0
    private var closingFenceCandidate = false
    private var leadingSpaces = 0
    private var atLineStart = true

    init(profile: ThoughtProfile) {
        mode = profile.mode
        nativePaths = profile.nativeFieldPaths
        pairs = profile.markerPairs.filter { !$0.open.isEmpty && !$0.close.isEmpty }
            .map { (Array($0.open.unicodeScalars), Array($0.close.unicodeScalars)) }
    }
    var markersActive: Bool { mode == .markers || mode == .both || mode == .auto }

    func feed(delta: [String: JSONValue]) -> Outcome {
        guard !finished else { return Outcome() }
        var out = Outcome()
        if mode == .native || mode == .both || (mode == .auto && activeSource != .markers) {
            // Alias paths have priority order; never concatenate duplicate aliases.
            if let text = nativePaths.lazy.compactMap({ JsonHelpers.string(at: $0, in: delta) })
                .first(where: { !$0.isEmpty }) {
                nativeActive = true
                if activeSource == .none { activeSource = .native }
                out.thought = text
            }
        }
        if let text = JsonHelpers.string(at: "content", in: delta), !text.isEmpty {
            if markersActive {
                pending.append(contentsOf: text.unicodeScalars)
                drain(final: false, into: &out)
            } else { out.answer = text }
        }
        return out
    }

    /// Also use on Stop/error: an unclosed recognized thought remains thought.
    func finish() -> Outcome {
        guard !finished else { return Outcome() }
        finished = true
        var out = Outcome()
        if markersActive { drain(final: true, into: &out) }
        return out
    }

    private func emit(_ text: String, into out: inout Outcome) {
        guard !text.isEmpty else { return }
        if openPair != nil {
            if mode != .auto || activeSource != .native {
                if out.thought == nil { out.thought = "" }; out.thought?.append(text)
            }
        } else { if out.answer == nil { out.answer = "" }; out.answer?.append(text) }
    }

    private func position(after scalar: Unicode.Scalar) {
        if scalar == "\n" || scalar == "\r" {
            if closingFenceCandidate { fenceChar = nil; fenceLength = 0 }
            closingFenceCandidate = false
            atLineStart = true; leadingSpaces = 0
        } else {
            if closingFenceCandidate && scalar != " " && scalar != "\t" {
                closingFenceCandidate = false
            }
            if atLineStart && scalar == " " && leadingSpaces < 3 { leadingSpaces += 1 }
            else { atLineStart = false }
        }
    }

    private func endRun(into out: inout Outcome) {
        guard let char = runChar else { return }
        if let fence = fenceChar {
            if runAtLineStart && char == fence && runCount >= fenceLength {
                closingFenceCandidate = true // close only if the rest of the line is blank
            }
        } else if inlineTicks == nil && runAtLineStart && runCount >= 3 {
            fenceChar = char; fenceLength = runCount
        } else if char == "`" {
            if inlineTicks == runCount { inlineTicks = nil }
            else if inlineTicks == nil { inlineTicks = runCount }
        }
        emit(String(repeating: String(char), count: runCount), into: &out)
        atLineStart = false
        runChar = nil; runCount = 0
    }

    private func drain(final: Bool, into out: inout Outcome) {
        var i = 0
        scan: while i < pending.count {
            let scalar = pending[i]
            if let char = runChar {
                if char == scalar { runCount += 1; i += 1; continue }
                endRun(into: &out)
            }
            if fenceChar == nil && inlineTicks == nil {
                let candidates: [(Int, [Unicode.Scalar])] = openPair.map { [($0, pairs[$0].close)] }
                    ?? pairs.enumerated().map { ($0.offset, $0.element.open) }
                for (pair, tag) in candidates {
                    let available = pending.count - i
                    let length = min(available, tag.count)
                    guard pending[i..<(i + length)].elementsEqual(tag.prefix(length)) else { continue }
                    if available < tag.count {
                        if !final { break scan }
                        continue
                    }
                    if openPair == nil {
                        openPair = pair
                        if activeSource == .none { activeSource = .markers }
                    } else { openPair = nil }
                    for ch in tag { position(after: ch) }
                    i += tag.count
                    continue scan
                }
            }
            if scalar == "`" || (scalar == "~" && inlineTicks == nil) {
                runChar = scalar; runCount = 1
                runAtLineStart = atLineStart
                // A new delimiter run invalidates a previous closing candidate.
                closingFenceCandidate = false
                i += 1
                continue
            }
            emit(String(scalar), into: &out)
            position(after: scalar)
            i += 1
        }
        if i > 0 { pending.removeFirst(i) }
        if final { endRun(into: &out) }
    }
}
