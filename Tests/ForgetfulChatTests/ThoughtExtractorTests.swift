import Testing
@testable import ForgetfulChat

struct ThoughtExtractorTests {
    private func extract(_ chunks: [String], profile: ThoughtProfile = .default) -> (String, String) {
        let scanner = ThoughtExtractor(profile: profile)
        var thought = "", answer = ""
        for chunk in chunks {
            let out = scanner.feed(delta: ["content": .string(chunk)])
            thought += out.thought ?? ""; answer += out.answer ?? ""
        }
        let out = scanner.finish(); thought += out.thought ?? ""; answer += out.answer ?? ""
        return (thought, answer)
    }
    private func assertEverySplit(_ input: String, thought: String, answer: String, profile: ThoughtProfile = .default,
                                  file: StaticString = #filePath, line: UInt = #line) {
        let scalars = Array(input.unicodeScalars)
        func text(_ scalars: ArraySlice<Unicode.Scalar>) -> String { String(String.UnicodeScalarView(scalars)) }
        for i in 0...scalars.count {
            let result = extract([text(scalars[..<i]), text(scalars[i...])], profile: profile)
            #expect((result.0) == (thought), "thought at scalar split \(i)", sourceLocation: SourceLocation(fileID: String(describing: file), filePath: String(describing: file), line: Int(line), column: 1))
            #expect((result.1) == (answer), "answer at scalar split \(i)", sourceLocation: SourceLocation(fileID: String(describing: file), filePath: String(describing: file), line: Int(line), column: 1))
        }
        let result = extract(scalars.map(String.init), profile: profile)
        #expect((result.0) == (thought), sourceLocation: SourceLocation(fileID: String(describing: file), filePath: String(describing: file), line: Int(line), column: 1))
        #expect((result.1) == (answer), sourceLocation: SourceLocation(fileID: String(describing: file), filePath: String(describing: file), line: Int(line), column: 1))
    }
    @Test func testThoughtNeverLeaksIntoAnswer() {
        assertEverySplit("Before<think>private 🌍</think>Answer", thought: "private 🌍", answer: "BeforeAnswer")
    }
    @Test func testRepeatedPairsOrphanCloseAndNestedOpener() {
        assertEverySplit("</think><think>a<think>b</think>x<thinking>c</thinking>", thought: "a<think>bc", answer: "</think>x")
    }
    @Test func testUnclosedThoughtAndOpeningPrefixAtEOF() {
        assertEverySplit("a<think>hidden</thi", thought: "hidden</thi", answer: "a")
        assertEverySplit("a<thi", thought: "", answer: "a<thi")
    }
    @Test func testInlineCodeAndFencesRemainLiteral() {
        let literal = "`<think>a</think>`\n``<think>b</think>``\n```swift\n<think>c</think>\n```\n~~~\n<think>d</think>\n~~~\n"
        assertEverySplit(literal + "<think>real</think>ok", thought: "real", answer: literal + "ok")
    }
    @Test func testOnlyMatchingBlankFenceLineClosesCode() {
        let literal = "   ````swift\n<think>a</think>\n```\n```` extra\n<think>b</think>\n    ````\n<think>c</think>\n```` \t\n"
        assertEverySplit(literal + "<think>real</think>", thought: "real", answer: literal)
    }
    @Test func testOrdinaryTildeIsNotInlineCode() {
        assertEverySplit("~<think>real</think>~", thought: "real", answer: "~~")
    }
    @Test func testPlainTextStreamsWithoutNewline() {
        let scanner = ThoughtExtractor(profile: .default)
        #expect((scanner.feed(delta: ["content": .string("Hello")]).answer) == ("Hello"))
        #expect((scanner.finish().answer) == nil)
        #expect((scanner.finish().answer) == nil)
        #expect((scanner.feed(delta: ["content": .string("late")]).answer) == nil)
    }
    @Test func testNativeAliasPriorityAndAnswerDoesNotSelectSource() {
        let s = ThoughtExtractor(profile: .default)
        #expect((s.feed(delta: ["content": .string("Hello")]).answer) == ("Hello"))
        #expect((s.activeSource) == (.none))
        let out = s.feed(delta: ["reasoning_content": .string(""), "reasoning": .string("once"), "thinking": .string("duplicate")])
        #expect((out.thought) == ("once"))
        #expect((s.activeSource) == (.native))
        let marker = s.feed(delta: ["content": .string("<think>duplicate</think>answer")])
        #expect((marker.thought) == nil); #expect((marker.answer) == ("answer"))
    }
    @Test func testAutoMarkerSourceIgnoresLaterNativeFields() {
        let s = ThoughtExtractor(profile: .default)
        #expect((s.feed(delta: ["content": .string("<think>first")]).thought) == ("first"))
        let out = s.feed(delta: ["reasoning": .string("duplicate"), "content": .string(" second</think>answer")])
        #expect((out.thought) == (" second")); #expect((out.answer) == ("answer"))
    }
    @Test func testNativeWinsSameDeltaAndDedupRemainsAtFinish() {
        let s = ThoughtExtractor(profile: .default)
        let out = s.feed(delta: ["reasoning_content": .string("once"), "content": .string("<think>duplicate</thi")])
        #expect((out.thought) == ("once")); #expect((out.answer) == nil)
        #expect((s.finish().thought) == nil)
    }
    @Test func testBothNativeOnlyMarkersOnlyAndOff() {
        for (mode, expectedThought, expectedAnswer) in [(ThoughtMode.both,"nativehidden","answer"), (.native,"native","<think>hidden</think>answer"), (.markers,"hidden","answer"), (.off,"","<think>hidden</think>answer")] {
            var profile = ThoughtProfile.default; profile.mode = mode
            let s = ThoughtExtractor(profile: profile)
            let out = s.feed(delta: ["reasoning": .string("native"), "content": .string("<think>hidden</think>answer")])
            #expect((out.thought ?? "") == (expectedThought)); #expect((out.answer) == (expectedAnswer))
        }
    }
    @Test func testLiteralCustomMarkersAndOrderedOverlappingPairs() {
        let p = ThoughtProfile(mode: .markers, nativeFieldPaths: [], markerPairs: [MarkerPair(open:"[[🌍",close:"🌍]]")])
        assertEverySplit("a[[🌍secret🌍]]b", thought: "secret", answer: "ab", profile: p)
        let ordered = ThoughtProfile(mode: .markers, nativeFieldPaths: [], markerPairs: [MarkerPair(open:"<ab",close:"x>"),MarkerPair(open:"<a",close:"y>")])
        assertEverySplit("<absecretx>ok", thought: "secret", answer: "ok", profile: ordered)
    }
    @Test func testLongLineDoesNotWaitForNewline() {
        let text = String(repeating:"x",count:100_000)
        let scanner = ThoughtExtractor(profile:.default)
        #expect((scanner.feed(delta:["content":.string(text)]).answer) == (text))
    }
}
