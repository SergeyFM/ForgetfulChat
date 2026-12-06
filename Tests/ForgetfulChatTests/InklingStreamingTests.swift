// InklingStreamingTests.swift — native reasoning streams and long-prefill heartbeat regressions.
import Foundation
import Testing
@testable import ForgetfulChat

/// Checks observed native stream shapes without model-specific output rewriting.
struct InklingStreamingTests {
    /// A native thought followed by numeric answer deltas stays separated across consecutive responses.
    @Test func nativeReasoningDoesNotDuplicateNumericAnswers() throws {
        for expected in ["221", "203"] {
            let events = [
                #"{"choices":[{"index":0,"delta":{"role":"assistant","content":""},"finish_reason":null}]}"#,
                #"{"choices":[{"index":0,"delta":{"role":"assistant"}}]}"#,
                #"{"choices":[{"index":0,"delta":{"reasoning_content":"Compute the integer."}}]}"#,
                "{\"choices\":[{\"index\":0,\"delta\":{\"content\":\"\(expected.prefix(2))\"}}]}",
                "{\"choices\":[{\"index\":0,\"delta\":{\"content\":\"\(expected.suffix(1))\"}}]}",
                #"{"choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}"#
            ]
            let wire = events.map { "data: \($0)\n\n" }.joined() + "data: [DONE]\n\n"
            for stride in [1, 7, wire.utf8.count] {
                var parser = SseParser()
                let extractor = ThoughtExtractor(profile: .default)
                let bytes = Array(wire.utf8)
                var answer = "", thought = ""
                for offset in Swift.stride(from: 0, to: bytes.count, by: stride) {
                    for token in parser.feed(Data(bytes[offset..<min(offset + stride, bytes.count)])) {
                        if case .event(let event) = token {
                            guard case .ok(let chunk) = SseChunkDecoder.decode(event) else {
                                Issue.record("Native fixture must decode"); continue
                            }
                            for choice in chunk.choices {
                                let output = extractor.feed(delta: choice.delta)
                                answer += output.answer ?? ""; thought += output.thought ?? ""
                            }
                        }
                    }
                }
                let tail = extractor.finish()
                answer += tail.answer ?? ""; thought += tail.thought ?? ""
                #expect(answer == expected)
                #expect(thought == "Compute the integer.")
            }
        }
    }

    /// Six minutes of heartbeat bytes keep idle alive but cannot extend the configured total deadline.
    @Test func longPrefillHeartbeatsRemainInvisibleAndRespectTotal() {
        let request = StreamRequest(url: URL(string: "https://example.invalid/v1/chat/completions")!,
            method: "POST", headers: [:], body: nil, firstByteTimeout: 120,
            idleTimeout: 60, totalTimeout: 1800, maxBodyBytes: 4096, redirectPolicy: .reject)
        var deadlines = StreamDeadlines(request: request, now: 0)
        var parser = SseParser()
        for second in stride(from: 5, through: 360, by: 5) {
            #expect(deadlines.failure(at: Double(second)) == nil)
            deadlines.receivedBytes(at: Double(second))
            let tokens = parser.feed(Data(": keepalive\n\ndata: {\"model\":\"keepalive\",\"choices\":[]}\n\ndata: {\"choices\":[{\"index\":0,\"delta\":{\"role\":\"assistant\",\"content\":\"\"},\"finish_reason\":null}]}\n\n".utf8))
            for token in tokens {
                switch token {
                case .comment: break
                case .event(let event):
                    guard case .ok(let chunk) = SseChunkDecoder.decode(event) else {
                        Issue.record("Heartbeat must decode"); continue
                    }
                    let extractor = ThoughtExtractor(profile: .default)
                    for choice in chunk.choices {
                        let output = extractor.feed(delta: choice.delta)
                        #expect(output.answer == nil)
                        #expect(output.thought == nil)
                        #expect(choice.finishReason == nil)
                    }
                    #expect(chunk.isKeepalive || chunk.choices.count == 1)
                default: Issue.record("Heartbeat cannot finish a stream")
                }
            }
        }
        deadlines.receivedBytes(at: 1799)
        guard case .totalTimeout? = deadlines.failure(at: 1800) else {
            Issue.record("Keepalives must preserve total timeout"); return
        }
    }
}
