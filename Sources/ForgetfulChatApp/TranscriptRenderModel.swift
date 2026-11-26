// TranscriptRenderModel.swift — stable streamed Markdown blocks and live-tail layout revisions.
import Foundation
import ForgetfulChat

/// Retains completed Markdown blocks while one unfinished answer block grows as plain selectable text.
struct TranscriptMarkdownPresentation {
    private(set) var source = ""
    private(set) var stableBlocks: [MarkdownBlock] = []
    private(set) var liveText = ""
    private(set) var layoutRevision: UInt64 = 0
    private var committedSourceLength = 0
    private var wasTerminal = false
    private var boundaryScanner = BoundaryScanner()

    /// Creates a presentation with an optional initial answer snapshot.
    init(source: String = "", isTerminal: Bool = false) {
        update(source: source, isTerminal: isTerminal)
    }

    /// Appends newly completed blocks and keeps the unfinished suffix in one stable text row.
    @discardableResult
    mutating func update(source newSource: String, isTerminal: Bool) -> Bool {
        guard newSource != source || isTerminal != wasTerminal else { return false }

        if !newSource.hasPrefix(source) {
            stableBlocks = []
            committedSourceLength = 0
            boundaryScanner = BoundaryScanner()
        }
        source = newSource
        wasTerminal = isTerminal

        let sourceLength = (source as NSString).length
        boundaryScanner.advance(source: source)
        let stableEnd = isTerminal ? sourceLength : boundaryScanner.stableEnd
        if stableEnd < committedSourceLength {
            stableBlocks = []
            committedSourceLength = 0
        }
        if stableEnd > committedSourceLength {
            let length = stableEnd - committedSourceLength
            let segment = (source as NSString).substring(with: NSRange(location: committedSourceLength, length: length))
            let displaySegment = Self.removingTrailingWhitespace(from: segment)
            stableBlocks.append(contentsOf: MarkdownBlockParser.parse(displaySegment))
            committedSourceLength = stableEnd
        }
        liveText = (source as NSString).substring(from: committedSourceLength)
        liveText = Self.removingTrailingWhitespace(from: liveText)

        if layoutRevision < .max { layoutRevision += 1 }
        return true
    }

    /// Returns stable blocks followed by one temporary plain-text block for the changing stream tail.
    var displayBlocks: [MarkdownBlock] {
        guard !liveText.isEmpty else { return stableBlocks }
        return stableBlocks + [.plainText(liveText)]
    }

    /// Removes one answer suffix's trailing whitespace without changing its interior or leading indentation.
    private static func removingTrailingWhitespace(from text: String) -> String {
        var result = text
        while result.last?.isWhitespace == true { result.removeLast() }
        return result
    }

    /// Scans only newly arrived complete lines to find safe block commits without reparsing the whole stream.
    private struct BoundaryScanner {
        private(set) var stableEnd = 0
        private var scannedLength = 0
        private var lineStart = 0
        private var openFence: FenceDelimiter?

        /// Advances through complete lines added since the previous update.
        mutating func advance(source: String) {
            let text = source as NSString
            if text.length < scannedLength { self = BoundaryScanner() }
            var searchStart = scannedLength
            while searchStart < text.length {
                let searchRange = NSRange(location: searchStart, length: text.length - searchStart)
                let lineFeed = text.range(of: "\n", options: [], range: searchRange)
                guard lineFeed.location != NSNotFound else { break }
                let rawLine = text.substring(with: NSRange(location: lineStart, length: lineFeed.location - lineStart))
                let lineEnd = NSMaxRange(lineFeed)
                scanCompleteLine(rawLine, startingAt: lineStart, endingAt: lineEnd)
                lineStart = lineEnd
                searchStart = lineEnd
            }
            scannedLength = text.length
        }

        /// Applies only parser-safe line boundaries, leaving incomplete text attached to the live tail.
        private mutating func scanCompleteLine(_ rawLine: String, startingAt offset: Int, endingAt lineEnd: Int) {
            let line = rawLine.last == "\r" ? String(rawLine.dropLast()) : rawLine
            if let fence = openFence {
                if Self.closesFence(line, matching: fence) {
                    openFence = nil
                    stableEnd = lineEnd
                }
            } else if let fence = Self.openingFence(in: line) {
                openFence = fence
                stableEnd = offset
            } else if Self.isCompleteHeading(line) {
                stableEnd = lineEnd
            } else if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                stableEnd = lineEnd
            }
        }

        /// Recognizes a possible opening fence with Markdown's three-space indentation allowance.
        private static func openingFence(in line: String) -> FenceDelimiter? {
            let characters = Array(line)
            var position = 0
            while position < characters.count, characters[position] == " ", position < 4 { position += 1 }
            guard position <= 3, position < characters.count,
                  characters[position] == "`" || characters[position] == "~" else { return nil }
            let delimiter = characters[position]
            let start = position
            while position < characters.count, characters[position] == delimiter { position += 1 }
            guard position - start >= 3 else { return nil }
            if delimiter == "`", characters[position...].contains("`") { return nil }
            return FenceDelimiter(character: delimiter, length: position - start)
        }

        /// Recognizes a complete ATX heading line that the Markdown parser treats as a standalone block.
        private static func isCompleteHeading(_ line: String) -> Bool {
            let characters = Array(line)
            var position = 0
            while position < characters.count, characters[position] == " ", position < 4 { position += 1 }
            guard position <= 3, position < characters.count, characters[position] == "#" else { return false }
            let start = position
            while position < characters.count, characters[position] == "#" { position += 1 }
            guard (1...6).contains(position - start) else { return false }
            return position == characters.count || characters[position].isWhitespace
        }

        /// Recognizes a closing fence only when it matches the opener and has no trailing annotation.
        private static func closesFence(_ line: String, matching fence: FenceDelimiter) -> Bool {
            let characters = Array(line)
            var position = 0
            while position < characters.count, characters[position] == " ", position < 4 { position += 1 }
            guard position <= 3, position < characters.count, characters[position] == fence.character else { return false }
            let start = position
            while position < characters.count, characters[position] == fence.character { position += 1 }
            guard position - start >= fence.length else { return false }
            return characters[position...].allSatisfy { $0 == " " || $0 == "\t" }
        }

        /// Represents the delimiter character and minimum length of an open Markdown code fence.
        private struct FenceDelimiter {
            let character: Character
            let length: Int
        }
    }
}
