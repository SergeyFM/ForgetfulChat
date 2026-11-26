import Foundation
import Testing
@testable import ForgetfulChat

struct SseParserTests {
    @Test func testStandardFramingAtEveryByteSplit() {
        let bytes = Array(": heartbeat\r\nid: ignored\r\ndata: Hello 🌍\r\ndata: second\r\n\r\ndata: [DONE]\r\n\r\n".utf8)
        let expected: [SseToken] = [.comment, .event("Hello 🌍\nsecond"), .done]
        for split in 0...bytes.count {
            var parser = SseParser()
            let tokens = parser.feed(Data(bytes[..<split])) + parser.feed(Data(bytes[split...])) + parser.endOfStream()
            #expect((tokens) == (expected), "byte split \(split)")
        }
        var parser = SseParser()
        #expect((bytes.flatMap { parser.feed(Data([$0])) } + parser.endOfStream()) == (expected))
    }
    @Test func testColonAndExactlyOneOptionalSpace() {
        var p = SseParser()
        #expect((p.feed(Data("data:one\ndata:  two\n\ndata ignored\n\ndata:\n\n".utf8))) == ([.event("one\n two")]))
    }
    @Test func testUnterminatedFinalEventIsDiscardedAndNoInventedDone() {
        var p = SseParser()
        #expect((p.feed(Data("data: partial".utf8))) == ([]))
        #expect((p.endOfStream()) == ([]))
        #expect((p.endOfStream()) == ([]))
        #expect((p.feed(Data("data: late\n\n".utf8))) == ([]))
    }
    @Test func testOversizedUnterminatedAndUnknownLinesFailOnce() {
        for prefix in ["data:", "unknown:", ":"] {
            var p = SseParser(eventMaxBytes: 16)
            #expect((p.feed(Data((prefix + String(repeating: "x", count: 100_000)).utf8))) == ([.oversizeEvent]))
            #expect((p.feed(Data("\n\ndata: later\n\n".utf8))) == ([]))
            #expect((p.endOfStream()) == ([]))
        }
    }
    @Test func testMultilineBudgetCannotBeResetWithoutEventBoundary() {
        var p = SseParser(eventMaxBytes: 15)
        #expect((p.feed(Data("data: a\ndata: b\ndata: c\n\n".utf8))) == ([.oversizeEvent]))
    }
    @Test func testMalformedUTF8IsTerminal() {
        var p = SseParser()
        #expect((p.feed(Data([0x64, 0x61, 0x74, 0x61, 0x3a, 0xff, 0x0a]))) == ([.invalidUTF8]))
        #expect((p.feed(Data("data: ignored\n\n".utf8))) == ([]))
        var partial = SseParser()
        #expect((partial.feed(Data([0xf0, 0x9f]))) == ([]))
        #expect((partial.endOfStream()) == ([.invalidUTF8]))
    }
    @Test func testBOMAndBareCRAtEveryByteSplit() {
        let bytes = Array("\u{feff}data: hello\r\rdata: [DONE]\r\r".utf8)
        for split in 0...bytes.count {
            var p = SseParser()
            let tokens = p.feed(Data(bytes[..<split])) + p.feed(Data(bytes[split...])) + p.endOfStream()
            #expect(tokens == [.event("hello"), .done])
        }
    }
    @Test func testDoneStopsFurtherEvents() {
        var p = SseParser()
        #expect((p.feed(Data("data: [DONE]\n\ndata: late\n\n".utf8))) == ([.done]))
    }
    @Test func testChunkIndexZeroFinishReasonAndUsage() {
        let json = #"{"choices":[{"index":1,"delta":{"content":"ignore"}},{"index":0,"delta":{"content":"answer"},"finish_reason":"length"}]}"#
        guard case .ok(let chunk) = SseChunkDecoder.decode(json) else { Issue.record("valid chunk rejected"); return }
        #expect((chunk.choices.count) == (1))
        #expect((chunk.choices.first?.delta["content"]) == (.string("answer")))
        #expect((chunk.choices.first?.finishReason) == ("length"))
        guard case .ok(let usage) = SseChunkDecoder.decode(#"{"choices":[],"usage":{"total_tokens":1}}"#) else { Issue.record("usage rejected"); return }
        #expect(usage.choices.isEmpty)
    }
    @Test func testMalformedAndProviderErrorChunks() {
        for bad in ["not json", "[]", "{}", #"{"choices":[{"index":1e100}]}"#, #"{"choices":[{"index":true}]}"#, #"{"choices":[{"index":0.5}]}"#, #"{"choices":[{"index":0,"delta":[]}]}"#] {
            guard case .malformed = SseChunkDecoder.decode(bad) else { Issue.record("accepted \(bad)"); continue }
        }
        guard case .providerError = SseChunkDecoder.decode(#"{"error":{"message":"synthetic error"}}"#) else { Issue.record("error not terminal"); return }
    }
}
