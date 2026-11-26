import Foundation
import Testing
@testable import ForgetfulChat

/// Verifies the streaming-safe Markdown block model and its AttributedString/Text rendering seam.
struct MarkdownTests {
    /// Re-parses accumulated Unicode-scalar chunks exactly as the streaming caller does.
    private func parseGrowingPrefixes(_ source: String, chunkSize: Int) -> [(String, [MarkdownBlock])] {
        guard chunkSize > 0 else { return [] }
        let scalars = Array(source.unicodeScalars)
        var accumulated = ""
        var results: [(String, [MarkdownBlock])] = []
        var start = 0
        while start < scalars.count {
            let length = min(chunkSize, scalars.count - start)
            let end = start + length
            let chunk = String(String.UnicodeScalarView(scalars[start..<end]))
            accumulated.append(contentsOf: chunk)
            results.append((accumulated, MarkdownBlockParser.parse(accumulated)))
            start = end
        }
        return results
    }

    /// Checks headings, prose, and quote content required by MD-01.
    @Test func testMD01HeadingsParagraphsAndQuotes() {
        let source = "# One\n\n## Two\n\n### Three\n\n#### Four\n\n##### Five\n\n###### Six\n\n> quoted\n> second line"
        let blocks = MarkdownBlockParser.parse(source)
        #expect(blocks[0] == .heading(level: 1, text: "One"))
        #expect(blocks[1] == .heading(level: 2, text: "Two"))
        #expect(blocks[2] == .heading(level: 3, text: "Three"))
        #expect(blocks[3] == .heading(level: 4, text: "Four"))
        #expect(blocks[4] == .heading(level: 5, text: "Five"))
        #expect(blocks[5] == .heading(level: 6, text: "Six"))
        #expect(blocks[6] == .quote(text: "quoted\nsecond line"))
        #expect(MarkdownRenderer.attributedString(for: blocks[0])?.font != nil)
    }

    /// Checks three-level mixed ordered/unordered list nesting and stable source markers.
    @Test func testMD01NestedOrderedAndUnorderedLists() {
        let blocks = MarkdownBlockParser.parse("1. first\n   - second\n     1) third\n2. fourth")
        guard case let .list(items) = blocks.first else { Issue.record("expected a list block"); return }
        #expect(items.map(\.marker) == ["1.", "2."])
        #expect(items.map(\.text) == ["first", "fourth"])
        #expect(items[0].children.map(\.marker) == ["-"])
        #expect(items[0].children[0].children.map(\.marker) == ["1)"])
        #expect(MarkdownRenderer.attributedString(for: blocks[0]).map { String($0.characters) } == "1. first\n  - second\n    1) third\n2. fourth")
    }

    /// Checks delimiter validation, alignment metadata, and exact table cell content.
    @Test func testMD01PipeTableHeaderRowsAndAlignment() {
        let source = "| Name | Value | Count |\n| :--- | :---: | ---: |\n| alpha | `x|y` | 1 |"
        let blocks = MarkdownBlockParser.parse(source)
        #expect(blocks == [.table(headerRow: ["Name", "Value", "Count"], rows: [["alpha", "`x|y`", "1"]], alignments: [.left, .center, .right])])
        let rendered = MarkdownRenderer.attributedString(for: blocks[0])
        #expect(rendered.map { String($0.characters) } == "Name | Value | Count\n:---- | :-----: | -----:\nalpha | x|y | 1")
        #expect(rendered?.runs.contains(where: { $0.inlinePresentationIntent?.contains(.code) == true }) == true)
    }

    /// Checks backtick and tilde fences, language tags, exact code text, and structured Copy values.
    @Test func testMD02FencedCodeWithAndWithoutLanguage() {
        let source = "```swift\nlet answer = 42\n```\n\n~~~\nplain code\n~~~"
        let blocks = MarkdownBlockParser.parse(source)
        #expect(blocks.count == 2)
        #expect(blocks[0] == .codeFence(language: "swift", text: "let answer = 42\n"))
        #expect(blocks[1] == .codeFence(language: nil, text: "plain code\n"))
        #expect(MarkdownRenderer.attributedString(for: blocks[0]) == nil)
        #expect(MarkdownRenderer.text(for: blocks[0]) == nil)
    }

    /// Checks that code survives long-line and literal-fence content without parser reinterpretation.
    @Test func testMD02FencedCodeLongLinesAndLiteralTags() {
        let longLine = String(repeating: "x", count: 100_000)
        let code = "<think>literal</think>\n```\n" + longLine
        let source = "````text\n" + code + "\n````"
        #expect(MarkdownBlockParser.parse(source) == [.codeFence(language: "text", text: code + "\n")])
    }

    /// Checks that incomplete fence prefixes remain exact literal text until a matching close arrives.
    @Test func testMD03IncompleteFencePrefixesAcrossChunkSizes() {
        let source = "before\n\n```swift\nlet value = 🌍\n```"
        for size in [1, 2, 5, 19, 64, Int.max] {
            let prefixes = parseGrowingPrefixes(source, chunkSize: size)
            #expect(prefixes.last?.1 == [.paragraph(text: "before"), .codeFence(language: "swift", text: "let value = 🌍\n")], "chunk size \(size)")
            for (prefix, blocks) in prefixes {
                if let opening = prefix.range(of: "```swift"), !prefix[opening.upperBound...].contains("\n```") {
                    #expect(blocks.contains(where: { if case .plainText = $0 { return true }; return false }))
                }
            }
        }
    }

    /// Checks that a table header stays literal until its delimiter row arrives, then accepts body rows incrementally.
    @Test func testMD03TableHeaderAndBodySplitAcrossChunks() {
        let header = "| Key | Value |"
        #expect(MarkdownBlockParser.parse(header) == [.plainText(header)])
        let withDelimiter = header + "\n| --- | --- |"
        #expect(MarkdownBlockParser.parse(withDelimiter) == [.table(headerRow: ["Key", "Value"], rows: [], alignments: [.left, .left])])

        let source = withDelimiter + "\n| alpha | one |\n| beta | two |"
        for size in [1, 3, 8, 31, Int.max] {
            let prefixes = parseGrowingPrefixes(source, chunkSize: size)
            #expect(prefixes.last?.1 == [.table(headerRow: ["Key", "Value"], rows: [["alpha", "one"], ["beta", "two"]], alignments: [.left, .left])], "chunk size \(size)")
            #expect(prefixes.allSatisfy { !$0.1.isEmpty }, "every prefix stays readable at chunk size \(size)")
        }
    }

    /// Checks unmatched inline-code delimiters remain literal and become styled only after closure.
    @Test func testMD03IncompleteInlineCodeAndCompletedInlineCode() {
        let partial = "before `unfinished 🌍"
        #expect(MarkdownBlockParser.parse(partial) == [.paragraph(text: partial)])
        #expect(MarkdownRenderer.attributedString(for: .paragraph(text: partial)).map { String($0.characters) } == partial)
        let complete = "before `let x = 1` after"
        let blocks = MarkdownBlockParser.parse(complete)
        #expect(blocks == [.paragraph(text: complete)])
        let rendered = MarkdownRenderer.attributedString(for: blocks[0])
        #expect(rendered.map { String($0.characters) } == "before let x = 1 after")
        #expect(rendered?.runs.contains(where: { $0.inlinePresentationIntent?.contains(.code) == true && $0.font != nil }) == true)
    }

    /// Checks exact plain-text passthrough for empty, single-fragment, multiline, and CRLF inputs.
    @Test func testPlainTextPassesThroughUnchanged() {
        #expect(MarkdownBlockParser.parse("").isEmpty)
        for source in ["single fragment 🌍", "first\nsecond\n", "first\r\nsecond\r\n"] {
            let blocks = MarkdownBlockParser.parse(source)
            #expect(blocks == [.plainText(source)])
            #expect(MarkdownRenderer.attributedString(for: blocks[0]).map { String($0.characters) } == source)
        }
    }

    /// Checks malformed headings, delimiter runs, and unsupported syntax are preserved without trapping.
    @Test func testMalformedAndUnsupportedMarkupDoesNotCrash() {
        for source in ["####### not a heading", "```swift\nunfinished", "before `unfinished", "| not | a table |\n| -- | short |"] {
            let blocks = MarkdownBlockParser.parse(source)
            #expect(!blocks.isEmpty)
        }
        let raw = "<script>alert(1)</script> ![remote](https://example.invalid/image.png) $x^2$"
        let rawBlocks = MarkdownBlockParser.parse(raw)
        #expect(rawBlocks == [.paragraph(text: raw)])
        #expect(MarkdownRenderer.attributedString(for: rawBlocks[0]).map { String($0.characters) } == raw)
    }

    /// Checks links are represented as click-only attributes while remote Markdown images remain literal source.
    @Test func testMD04LinksAndImagesDoNotTriggerFetches() {
        let source = "![remote](https://example.invalid/image.png) and [site](https://example.invalid/path)"
        let rendered = MarkdownRenderer.attributedString(for: .paragraph(text: source))
        #expect(rendered.map { String($0.characters) } == "![remote](https://example.invalid/image.png) and site")
        #expect(rendered?.runs.contains(where: { $0.link?.absoluteString == "https://example.invalid/path" }) == true)
        #expect(rendered?.runs.contains(where: { $0.link?.absoluteString == "https://example.invalid/image.png" }) == false)
    }

    /// Checks emphasis and bold runs remain attributed while visible text omits only supported delimiters.
    @Test func testInlineEmphasisAndStrongAttributes() {
        let rendered = MarkdownRenderer.attributedString(for: .paragraph(text: "*soft* and **strong**"))
        #expect(rendered.map { String($0.characters) } == "soft and strong")
        #expect(rendered?.runs.contains(where: { $0.inlinePresentationIntent?.contains(.emphasized) == true }) == true)
        #expect(rendered?.runs.contains(where: { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true }) == true)
        let identifier = MarkdownRenderer.attributedString(for: .paragraph(text: "snake_case"))
        #expect(identifier.map { String($0.characters) } == "snake_case")
    }

    /// Checks the same accumulated source always produces the same ordered blocks across repeated parses and chunkings.
    @Test func testReparseDeterminismForAccumulatedText() {
        let source = "# Heading\n\n- first\n  - nested\n\n| A | B |\n| --- | --- |\n| x | y |\n\n```swift\nlet x = 1\n```"
        let expected = MarkdownBlockParser.parse(source)
        #expect(MarkdownBlockParser.parse(source) == expected)
        for size in [1, 4, 11, Int.max] {
            #expect(parseGrowingPrefixes(source, chunkSize: size).last?.1 == expected, "chunk size \(size)")
        }
    }

    /// Checks a large one-fragment input completes without numeric overflow or content loss.
    @Test func testHugeSingleFragmentRemainsPlainAndExact() {
        let source = String(repeating: "x", count: 1_000_000)
        let blocks = MarkdownBlockParser.parse(source)
        #expect(blocks == [.plainText(source)])
        #expect(MarkdownRenderer.attributedString(for: blocks[0]).map { $0.characters.count } == source.count)
    }

    /// Checks malformed deep lists stop at the grammar's four-level limit and remain readable.
    @Test func testListDepthIsBounded() {
        let source = "- one\n  - two\n    - three\n      - four\n        - five"
        let blocks = MarkdownBlockParser.parse(source)
        guard case let .list(items) = blocks.first else { Issue.record("expected a list"); return }
        #expect(items[0].children[0].children[0].children.count == 1)
        #expect(items[0].children[0].children[0].children[0].children.isEmpty)
        #expect(items[0].children[0].children[0].children[0].text.contains("- five"))
    }
}
