/// Parses accumulated assistant Markdown into deterministic blocks and exposes testable attributed-text rendering for the macOS UI.
/// The parser is stateless: callers reparse the complete accumulated answer after each fragment, so incomplete syntax can remain literal until it is complete.
import Foundation
import SwiftUI

/// A single list entry, retaining its source marker and recursively nested children.
public struct MarkdownListItem: Equatable, Sendable {
    /// The original unordered or ordered marker, such as `-` or `12.`.
    public let marker: String
    /// The entry's inline Markdown source without its list marker.
    public let text: String
    /// Nested entries below this item, limited by the parser to four levels overall.
    public let children: [MarkdownListItem]

    /// Creates a list item from its marker, text, and nested items.
    public init(marker: String, text: String, children: [MarkdownListItem] = []) {
        self.marker = marker
        self.text = text
        self.children = children
    }
}

/// The horizontal alignment declared by one Markdown table column.
public enum MarkdownTableAlignment: String, Equatable, Sendable {
    /// The column is left-aligned or has no explicit alignment.
    case left
    /// The column is centered.
    case center
    /// The column is right-aligned.
    case right
}

/// One ordered block parsed from an accumulated Markdown answer.
public enum MarkdownBlock: Equatable, Sendable {
    /// An ATX heading with a validated level from one through six.
    case heading(level: Int, text: String)
    /// A prose paragraph whose inline Markdown is interpreted by the renderer.
    case paragraph(text: String)
    /// A quoted paragraph whose inline content is rendered with a secondary style.
    case quote(text: String)
    /// A list tree whose item markers preserve ordered or unordered source syntax.
    case list(items: [MarkdownListItem])
    /// A pipe table with parsed header/body cells and column alignments.
    case table(headerRow: [String], rows: [[String]], alignments: [MarkdownTableAlignment])
    /// A closed fenced block retained as structured language and code for Copy/UI use.
    case codeFence(language: String?, text: String)
    /// Literal fallback content, including incomplete fences and unsupported syntax.
    case plainText(String)
}

/// Pure parser for the supported block subset; it never mutates or retains stream state.
public enum MarkdownBlockParser {
    private static let maximumListDepth = 4

    /// Parses the complete accumulated answer, preserving incomplete fences as literal text.
    public static func parse(_ source: String) -> [MarkdownBlock] {
        guard !source.isEmpty else { return [] }

        let lines = sourceLines(source)
        var blocks: [MarkdownBlock] = []
        var paragraph: [SourceLine] = []
        var index = 0

        /// Flushes the current soft-wrapped paragraph without changing its source line breaks.
        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            let text = paragraph.map(\.raw).joined(separator: "\n")
            blocks.append(.paragraph(text: text))
            paragraph.removeAll(keepingCapacity: true)
        }

        while index < lines.count {
            let line = lines[index]
            if line.content.trimmingCharacters(in: .whitespaces).isEmpty {
                flushParagraph()
                index += 1
                continue
            }

            if let fence = fenceOpening(line.content) {
                flushParagraph()
                if let close = closingFenceIndex(in: lines, after: index, opening: fence) {
                    let code = codeText(in: lines, from: index + 1, to: close)
                    blocks.append(.codeFence(language: fence.language, text: code))
                    index = close + 1
                } else {
                    blocks.append(.plainText(sourceText(in: lines, from: index, to: lines.count)))
                    index = lines.count
                }
                continue
            }

            if let heading = parseHeading(line.content) {
                flushParagraph()
                blocks.append(.heading(level: heading.level, text: heading.text))
                index += 1
                continue
            }

            if let quote = quoteContent(line.content) {
                flushParagraph()
                var quotedLines: [String] = []
                while index < lines.count, let content = quoteContent(lines[index].content) {
                    quotedLines.append(content)
                    index += 1
                }
                blocks.append(.quote(text: quotedLines.isEmpty ? quote : quotedLines.joined(separator: "\n")))
                continue
            }

            if let marker = listMarker(line.content) {
                flushParagraph()
                let items = parseListLevel(lines, index: &index, baseIndent: marker.indent, depth: 1)
                blocks.append(.list(items: items))
                continue
            }

            if index + 1 < lines.count,
               let header = tableCells(line.content),
               let delimiterCells = tableCells(lines[index + 1].content),
               let alignments = tableAlignments(delimiterCells),
               header.count == alignments.count {
                flushParagraph()
                index += 2
                var rows: [[String]] = []
                while index < lines.count,
                      !lines[index].content.trimmingCharacters(in: .whitespaces).isEmpty,
                      let cells = tableCells(lines[index].content) {
                    rows.append(cells)
                    index += 1
                }
                blocks.append(.table(headerRow: header, rows: rows, alignments: alignments))
                continue
            }

            paragraph.append(line)
            index += 1
        }
        flushParagraph()

        // A source with no recognized Markdown remains byte-for-character text, including its original line endings.
        if !blocks.contains(where: isStructuredBlock), !containsInlineMarkdown(source) {
            return [.plainText(source)]
        }
        return blocks
    }

    /// Converts source lines into content plus an exact line-feed-presence flag.
    private static func sourceLines(_ source: String) -> [SourceLine] {
        let pieces = source.components(separatedBy: "\n")
        return pieces.enumerated().map { offset, raw in
            let content = raw.last == "\r" ? String(raw.dropLast()) : raw
            return SourceLine(raw: raw, content: content, hasLineFeed: offset + 1 < pieces.count)
        }
    }

    /// Recognizes one ATX heading and returns its validated level and unmarked text.
    private static func parseHeading(_ line: String) -> (level: Int, text: String)? {
        var cursor = line.startIndex
        var spaces = 0
        while cursor < line.endIndex, line[cursor] == " ", spaces < 4 {
            spaces += 1
            cursor = line.index(after: cursor)
        }
        guard spaces <= 3, cursor < line.endIndex, line[cursor] == "#" else { return nil }

        var level = 0
        while cursor < line.endIndex, line[cursor] == "#" {
            level = min(7, level + 1)
            cursor = line.index(after: cursor)
        }
        guard (1...6).contains(level), cursor == line.endIndex || line[cursor].isWhitespace else { return nil }
        while cursor < line.endIndex, line[cursor].isWhitespace { cursor = line.index(after: cursor) }

        var text = String(line[cursor...]).trimmingCharacters(in: .whitespacesAndNewlines)
        while text.last == "#" {
            var end = text.endIndex
            while end > text.startIndex {
                let previous = text.index(before: end)
                guard text[previous] == "#" else { break }
                end = previous
            }
            let beforeHashes = text[..<end]
            guard beforeHashes.last?.isWhitespace == true else { break }
            text = String(beforeHashes).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return (level, text)
    }

    /// Removes a single blockquote marker from a line with up to three leading spaces.
    private static func quoteContent(_ line: String) -> String? {
        var cursor = line.startIndex
        var spaces = 0
        while cursor < line.endIndex, line[cursor] == " ", spaces < 4 {
            spaces += 1
            cursor = line.index(after: cursor)
        }
        guard spaces <= 3, cursor < line.endIndex, line[cursor] == ">" else { return nil }
        cursor = line.index(after: cursor)
        if cursor < line.endIndex, line[cursor] == " " { cursor = line.index(after: cursor) }
        return String(line[cursor...])
    }

    /// Recognizes a valid opening fence with up to three leading spaces and an optional language tag.
    private static func fenceOpening(_ line: String) -> Fence? {
        var cursor = line.startIndex
        var spaces = 0
        while cursor < line.endIndex, line[cursor] == " ", spaces < 4 {
            spaces += 1
            cursor = line.index(after: cursor)
        }
        guard spaces <= 3, cursor < line.endIndex else { return nil }
        let delimiter = line[cursor]
        guard delimiter == "`" || delimiter == "~" else { return nil }

        var length = 0
        while cursor < line.endIndex, line[cursor] == delimiter {
            length = increment(length, by: 1)
            cursor = line.index(after: cursor)
        }
        guard length >= 3 else { return nil }

        let info = line[cursor...].trimmingCharacters(in: .whitespacesAndNewlines)
        if delimiter == "`", info.contains("`") { return nil }
        let language = info.split(whereSeparator: \.isWhitespace).first.map(String.init)
        return Fence(delimiter: delimiter, length: length, language: language)
    }

    /// Finds a matching closing fence without accepting a shorter or annotated delimiter line.
    private static func closingFenceIndex(in lines: [SourceLine], after openingIndex: Int, opening: Fence) -> Int? {
        guard openingIndex + 1 < lines.count else { return nil }
        for index in (openingIndex + 1)..<lines.count {
            let characters = Array(lines[index].content)
            var cursor = 0
            while cursor < characters.count, characters[cursor] == " ", cursor < 4 { cursor += 1 }
            guard cursor <= 3, cursor < characters.count, characters[cursor] == opening.delimiter else { continue }
            let start = cursor
            while cursor < characters.count, characters[cursor] == opening.delimiter { cursor += 1 }
            guard cursor - start >= opening.length else { continue }
            if characters[cursor...].allSatisfy({ $0 == " " || $0 == "\t" }) { return index }
        }
        return nil
    }

    /// Extracts exact code text, retaining source carriage returns and line feeds.
    private static func codeText(in lines: [SourceLine], from start: Int, to end: Int) -> String {
        guard start < end else { return "" }
        var result = ""
        for line in lines[start..<end] {
            result.append(line.raw)
            if line.hasLineFeed { result.append("\n") }
        }
        return result
    }

    /// Reconstructs a literal source slice, including each source line feed.
    private static func sourceText(in lines: [SourceLine], from start: Int, to end: Int) -> String {
        guard start < end else { return "" }
        var result = ""
        for line in lines[start..<end] {
            result.append(line.raw)
            if line.hasLineFeed { result.append("\n") }
        }
        return result
    }

    /// Parses a same-indentation list level and recursively attaches indented children up to four levels.
    private static func parseListLevel(_ lines: [SourceLine], index: inout Int, baseIndent: Int, depth: Int) -> [MarkdownListItem] {
        var items: [MarkdownListItem] = []
        while index < lines.count, let marker = listMarker(lines[index].content), marker.indent == baseIndent {
            var text = marker.text
            var children: [MarkdownListItem] = []
            index += 1

            while index < lines.count {
                let line = lines[index]
                if line.content.trimmingCharacters(in: .whitespaces).isEmpty { break }
                if let nested = listMarker(line.content), nested.indent > baseIndent {
                    if depth < maximumListDepth {
                        children.append(contentsOf: parseListLevel(lines, index: &index, baseIndent: nested.indent, depth: depth + 1))
                    } else {
                        text += "\n" + line.raw
                        index += 1
                    }
                    continue
                }
                if let sibling = listMarker(line.content), sibling.indent <= baseIndent { break }

                let indentation = leadingIndent(in: line.content)
                if indentation > baseIndent {
                    text += "\n" + line.content.dropFirst(min(line.content.count, increment(baseIndent, by: 1)))
                    index += 1
                    continue
                }
                break
            }
            items.append(MarkdownListItem(marker: marker.marker, text: text, children: children))
        }
        return items
    }

    /// Parses an unordered bullet or decimal-looking ordered marker without converting its label to an integer.
    private static func listMarker(_ line: String) -> ListMarker? {
        var cursor = line.startIndex
        var indent = 0
        while cursor < line.endIndex {
            if line[cursor] == " " {
                indent = increment(indent, by: 1)
            } else if line[cursor].isWhitespace {
                indent = increment(indent, by: 4)
            } else {
                break
            }
            cursor = line.index(after: cursor)
        }
        guard cursor < line.endIndex else { return nil }

        let markerStart = cursor
        if line[cursor] == "-" || line[cursor] == "+" || line[cursor] == "*" {
            cursor = line.index(after: cursor)
            guard cursor == line.endIndex || line[cursor].isWhitespace else { return nil }
        } else {
            while cursor < line.endIndex, line[cursor].isASCII && line[cursor].isNumber { cursor = line.index(after: cursor) }
            guard cursor > markerStart, cursor < line.endIndex, (line[cursor] == "." || line[cursor] == ")") else { return nil }
            cursor = line.index(after: cursor)
            guard cursor == line.endIndex || line[cursor].isWhitespace else { return nil }
        }

        let marker = String(line[markerStart..<cursor])
        while cursor < line.endIndex, line[cursor].isWhitespace { cursor = line.index(after: cursor) }
        return ListMarker(indent: indent, marker: marker, text: String(line[cursor...]))
    }

    /// Measures leading space indentation with a saturating counter to avoid integer wraparound.
    private static func leadingIndent(in line: String) -> Int {
        var indent = 0
        for character in line {
            if character == " " { indent = increment(indent, by: 1) }
            else if character == "\t" { indent = increment(indent, by: 4) }
            else { break }
        }
        return indent
    }

    /// Adds indentation with saturation instead of wrapping on theoretical oversized input.
    private static func increment(_ value: Int, by amount: Int) -> Int {
        let result = value.addingReportingOverflow(amount)
        return result.overflow ? Int.max : result.partialValue
    }

    /// Splits a pipe row while preserving escaped pipes and pipes inside inline-code spans.
    private static func tableCells(_ line: String) -> [String]? {
        guard line.contains("|") else { return nil }
        let characters = Array(line)
        var cells: [String] = []
        var cell = ""
        var cursor = 0
        var codeDelimiterLength = 0
        var isEscaped = false

        while cursor < characters.count {
            let character = characters[cursor]
            if isEscaped {
                cell.append(character)
                isEscaped = false
                cursor += 1
                continue
            }
            if character == "\\" {
                isEscaped = true
                cursor += 1
                continue
            }
            if character == "`" {
                var end = cursor
                while end < characters.count, characters[end] == "`" { end += 1 }
                let length = end - cursor
                if codeDelimiterLength == 0 { codeDelimiterLength = length }
                else if codeDelimiterLength == length { codeDelimiterLength = 0 }
                for _ in cursor..<end { cell.append("`") }
                cursor = end
                continue
            }
            if character == "|", codeDelimiterLength == 0 {
                cells.append(cell.trimmingCharacters(in: .whitespaces))
                cell = ""
            } else {
                cell.append(character)
            }
            cursor += 1
        }
        if isEscaped { cell.append("\\") }
        cells.append(cell.trimmingCharacters(in: .whitespaces))

        if line.trimmingCharacters(in: .whitespaces).hasPrefix("|"), cells.first == "" { cells.removeFirst() }
        if line.trimmingCharacters(in: .whitespaces).hasSuffix("|"), cells.last == "" { cells.removeLast() }
        return cells.isEmpty ? nil : cells
    }

    /// Validates table delimiter cells and returns the declared per-column alignment.
    private static func tableAlignments(_ cells: [String]) -> [MarkdownTableAlignment]? {
        var alignments: [MarkdownTableAlignment] = []
        for cell in cells {
            let value = cell.trimmingCharacters(in: .whitespaces)
            let leftAligned = value.hasPrefix(":")
            let rightAligned = value.hasSuffix(":")
            let start = leftAligned ? value.index(after: value.startIndex) : value.startIndex
            let end = rightAligned ? value.index(before: value.endIndex) : value.endIndex
            guard start <= end else { return nil }
            let dashes = value[start..<end]
            guard dashes.count >= 3, dashes.allSatisfy({ $0 == "-" }) else { return nil }
            if leftAligned && rightAligned { alignments.append(.center) }
            else if rightAligned { alignments.append(.right) }
            else { alignments.append(.left) }
        }
        return alignments.isEmpty ? nil : alignments
    }

    /// Reports whether a block carries structural Markdown semantics rather than ordinary prose.
    private static func isStructuredBlock(_ block: MarkdownBlock) -> Bool {
        switch block {
        case .heading, .quote, .list, .table, .codeFence: return true
        case .paragraph, .plainText: return false
        }
    }

    /// Detects supported inline markers so plain source can use an exact pass-through block.
    private static func containsInlineMarkdown(_ source: String) -> Bool {
        source.contains("`") || source.contains("**") || source.contains("__") || source.contains("*") || source.contains("_") || source.contains("](")
    }

    /// A source line with its raw contents and normalized block-detection form.
    private struct SourceLine {
        /// The exact text before the line-feed terminator, including a carriage return when present.
        let raw: String
        /// The line content without a CRLF carriage return for syntax recognition.
        let content: String
        /// Whether the original source terminated this line with a line feed.
        let hasLineFeed: Bool
    }

    /// A fenced-code delimiter and its optional first info-string word.
    private struct Fence {
        /// The backtick or tilde delimiter character.
        let delimiter: Character
        /// The minimum closing delimiter length.
        let length: Int
        /// The first info-string token, if provided.
        let language: String?
    }

    /// A list marker with an unconverted label and its source indentation.
    private struct ListMarker {
        /// The indentation width used to form nested levels.
        let indent: Int
        /// The original ordered or unordered marker.
        let marker: String
        /// The remaining item source after the marker and whitespace.
        let text: String
    }
}

/// Converts non-code Markdown blocks into testable SwiftUI attributed text.
public enum MarkdownRenderer {
    /// Builds a styled attributed value for one renderable block, returning nil for structured code fences.
    public static func attributedString(for block: MarkdownBlock) -> AttributedString? {
        switch block {
        case let .heading(level, text):
            var result = inlineAttributedString(text)
            result.font = .system(size: headingSize(level), weight: .bold)
            return result
        case let .paragraph(text):
            return inlineAttributedString(text)
        case let .quote(text):
            var result = inlineAttributedString(text)
            result.foregroundColor = .secondary
            return result
        case let .list(items):
            var result = AttributedString()
            appendList(items, depth: 0, to: &result)
            return result
        case let .table(headerRow, rows, alignments):
            return tableAttributedString(headerRow: headerRow, rows: rows, alignments: alignments)
        case let .plainText(text):
            return AttributedString(text)
        case .codeFence:
            return nil
        }
    }

    /// Wraps a block's attributed value in SwiftUI Text; it does not lay out or render a view.
    public static func text(for block: MarkdownBlock) -> Text? {
        guard let value = attributedString(for: block) else { return nil }
        return Text(value)
    }

    /// Selects a stable heading font size for each supported ATX level.
    private static func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: 28
        case 2: 24
        case 3: 20
        case 4: 18
        case 5: 16
        default: 14
        }
    }

    /// Appends each list line and nested child in source order with deterministic indentation.
    private static func appendList(_ items: [MarkdownListItem], depth: Int, to result: inout AttributedString) {
        for (index, item) in items.enumerated() {
            if !result.characters.isEmpty { result.append(AttributedString("\n")) }
            result.append(AttributedString(String(repeating: "  ", count: depth) + item.marker + " "))
            result.append(inlineAttributedString(item.text))
            if !item.children.isEmpty { appendList(item.children, depth: depth + 1, to: &result) }
            _ = index
        }
    }

    /// Renders tables with explicit separators and styled headers because Foundation's flattened table text omits cell boundaries.
    private static func tableAttributedString(headerRow: [String], rows: [[String]], alignments: [MarkdownTableAlignment]) -> AttributedString {
        var result = AttributedString()
        appendTableRow(headerRow, header: true, to: &result)
        if !headerRow.isEmpty {
            result.append(AttributedString("\n"))
            let divider = headerRow.enumerated().map { element in
                let (index, header) = element
                let cell = String(repeating: "-", count: max(3, header.count))
                let alignment = index < alignments.count ? alignments[index] : .left
                switch alignment {
                case .left: return ":" + cell
                case .center: return ":" + cell + ":"
                case .right: return cell + ":"
                }
            }
            result.append(AttributedString(divider.joined(separator: " | ")))
        }
        for row in rows {
            result.append(AttributedString("\n"))
            appendTableRow(row, header: false, to: &result)
        }
        return result
    }

    /// Appends one pipe-separated table row and applies emphasis to header cell runs.
    private static func appendTableRow(_ cells: [String], header: Bool, to result: inout AttributedString) {
        for (index, cell) in cells.enumerated() {
            if index > 0 { result.append(AttributedString(" | ")) }
            var value = inlineAttributedString(cell)
            if header { value.inlinePresentationIntent = .stronglyEmphasized }
            result.append(value)
        }
    }

    /// Parses safe inline code/emphasis/links while leaving raw HTML, images, and math literal.
    private static func inlineAttributedString(_ source: String) -> AttributedString {
        var result = AttributedString()
        var cursor = source.startIndex
        var plainStart = cursor

        /// Appends the uninterpreted source preceding the current syntax token.
        func appendPlain(until end: String.Index) {
            guard plainStart < end else { return }
            result.append(AttributedString(String(source[plainStart..<end])))
        }

        while cursor < source.endIndex {
            if source[cursor] == "`", let span = codeSpan(in: source, at: cursor) {
                appendPlain(until: cursor)
                var code = AttributedString(String(source[span.content]))
                code.inlinePresentationIntent = .code
                code.font = .system(.body, design: .monospaced)
                result.append(code)
                cursor = span.end
                plainStart = cursor
                continue
            }

            if source[cursor] == "[", (cursor == source.startIndex || source[source.index(before: cursor)] != "!"),
               let link = linkSpan(in: source, at: cursor) {
                appendPlain(until: cursor)
                var label = AttributedString(String(source[link.label]))
                label.link = link.url
                label.underlineStyle = .single
                result.append(label)
                cursor = link.end
                plainStart = cursor
                continue
            }

            if let emphasis = emphasisSpan(in: source, at: cursor) {
                appendPlain(until: cursor)
                var value = AttributedString(String(source[emphasis.content]))
                value.inlinePresentationIntent = emphasis.strong ? .stronglyEmphasized : .emphasized
                result.append(value)
                cursor = emphasis.end
                plainStart = cursor
                continue
            }
            cursor = source.index(after: cursor)
        }
        appendPlain(until: source.endIndex)
        return result
    }

    /// Locates a matching backtick run without interpreting unmatched streaming prefixes.
    private static func codeSpan(in source: String, at start: String.Index) -> (content: Range<String.Index>, end: String.Index)? {
        var openingEnd = start
        while openingEnd < source.endIndex, source[openingEnd] == "`" { openingEnd = source.index(after: openingEnd) }
        let delimiterLength = source.distance(from: start, to: openingEnd)
        var cursor = openingEnd
        while cursor < source.endIndex {
            if source[cursor] != "`" {
                cursor = source.index(after: cursor)
                continue
            }
            var closingEnd = cursor
            while closingEnd < source.endIndex, source[closingEnd] == "`" { closingEnd = source.index(after: closingEnd) }
            if source.distance(from: cursor, to: closingEnd) == delimiterLength {
                return (openingEnd..<cursor, closingEnd)
            }
            cursor = closingEnd
        }
        return nil
    }

    /// Locates a simple inline link and permits only explicit HTTP(S) destinations.
    private static func linkSpan(in source: String, at start: String.Index) -> (label: Range<String.Index>, url: URL, end: String.Index)? {
        guard let labelEnd = source[start...].firstIndex(of: "]"),
              labelEnd < source.endIndex else { return nil }
        let openParenthesis = source.index(after: labelEnd)
        guard openParenthesis < source.endIndex, source[openParenthesis] == "(" else { return nil }
        let destinationStart = source.index(after: openParenthesis)
        guard let closeParenthesis = source[destinationStart...].firstIndex(of: ")") else { return nil }
        let destination = String(source[destinationStart..<closeParenthesis])
        guard let url = URL(string: destination), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return (source.index(after: start)..<labelEnd, url, source.index(after: closeParenthesis))
    }

    /// Locates paired emphasis or strong delimiters and avoids unclosed streaming prefixes.
    private static func emphasisSpan(in source: String, at start: String.Index) -> (content: Range<String.Index>, end: String.Index, strong: Bool)? {
        guard source[start] == "*" || source[start] == "_" else { return nil }
        let marker = source[start]
        let next = source.index(after: start)
        let strong = next < source.endIndex && source[next] == marker
        let markerLength = strong ? 2 : 1
        let contentStart = source.index(start, offsetBy: markerLength)
        guard contentStart < source.endIndex, !source[contentStart].isWhitespace else { return nil }
        if marker == "_", start > source.startIndex, isWordCharacter(source[source.index(before: start)]) { return nil }

        var cursor = contentStart
        while cursor < source.endIndex {
            guard source[cursor] == marker else {
                cursor = source.index(after: cursor)
                continue
            }
            var closeEnd = cursor
            while closeEnd < source.endIndex, source[closeEnd] == marker { closeEnd = source.index(after: closeEnd) }
            if source.distance(from: cursor, to: closeEnd) == markerLength,
               cursor > contentStart,
               !source[source.index(before: cursor)].isWhitespace,
               (marker != "_" || closeEnd == source.endIndex || !isWordCharacter(source[closeEnd])) {
                return (contentStart..<cursor, closeEnd, strong)
            }
            cursor = closeEnd
        }
        return nil
    }

    /// Identifies letters and numbers for preventing underscores in ordinary identifiers from becoming emphasis.
    private static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
    }
}
