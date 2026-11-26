// ImageToolStreamTests.swift — native image-tool stream assembly, terminal authorization and cancellation regressions.
import Foundation
import Testing
@testable import ForgetfulChat

/// Checks bounded indexed fragments independently of the transport's own SSE framing limit.
struct ImageToolAccumulatorTests {
    /// Joins split names, IDs and Unicode argument strings without exposing or altering the prepared JSON.
    @Test func splitFunctionFragmentsProduceExactArguments() throws {
        var accumulator = ImageToolCallAccumulator()
        try accumulator.append(Self.call(id: "call_", name: "generate_", arguments: #"{"images":[{"prompt":""#))
        try accumulator.append(Self.call(id: "one", name: "images", arguments: #"бабочка 🦋"}]}"#))
        #expect(try accumulator.completedArguments(finishReason: "tool_calls") == #"{"images":[{"prompt":"бабочка 🦋"}]}"#)
    }

    /// Rejects additional indices and duplicate calls in one delta instead of merging unrelated tool work.
    @Test func additionalCallsAreRejected() throws {
        var accumulator = ImageToolCallAccumulator()
        #expect(throws: ImageToolCallError.self) {
            try accumulator.append(.array([.object(["index": .number(1)])]))
        }
        let one = Self.call(id: "one", name: "generate_images", arguments: "{}")
        guard case .array(let entries) = one else { return }
        #expect(throws: ImageToolCallError.self) { try accumulator.append(.array(entries + entries)) }
    }

    /// Bounds arguments across many individually valid deltas before the next fragment can allocate excess retained data.
    @Test func accumulatedArgumentsHaveByteLimit() throws {
        var accumulator = ImageToolCallAccumulator()
        try accumulator.append(Self.call(id: "one", name: "generate_images", arguments: "{"))
        try accumulator.append(Self.call(arguments: String(repeating: " ", count: ImageToolCallAccumulator.maximumArgumentsBytes - 2)))
        try accumulator.append(Self.call(arguments: "}"))
        #expect(try accumulator.completedArguments(finishReason: "tool_calls").utf8.count == ImageToolCallAccumulator.maximumArgumentsBytes)
        #expect(throws: ImageToolCallError.self) { try accumulator.append(Self.call(arguments: "x")) }
    }

    /// Rejects unknown names, non-object JSON and unsuccessful terminals even when fragments are otherwise well formed.
    @Test func onlyCompleteExpectedObjectCanExecute() throws {
        for (name, arguments, reason) in [("other_tool", "{}", "tool_calls"), ("generate_images", "[]", "tool_calls"),
                                          ("generate_images", "{", "tool_calls"), ("generate_images", "{}", "length"),
                                          ("generate_images", "{}", "stop")] {
            var accumulator = ImageToolCallAccumulator()
            try accumulator.append(Self.call(id: "one", name: name, arguments: arguments))
            #expect(throws: ImageToolCallError.self) { try accumulator.completedArguments(finishReason: reason) }
        }
    }

    /// Builds one indexed function delta with optional fields exactly as fragmented streaming responses do.
    private static func call(id: String? = nil, name: String? = nil, arguments: String) -> JSONValue {
        var fields: [String: JSONValue] = ["index": .number(0)]
        if let id { fields["id"] = .string(id) }
        var function: [String: JSONValue] = ["arguments": .string(arguments)]
        if let name { function["name"] = .string(name) }
        fields["function"] = .object(function)
        return .array([.object(fields)])
    }
}

/// Exercises native image tools through the actual coordinator and scripted wire transport.
@Suite(.serialized)
@MainActor
struct ImageToolStreamTests {
    /// Receives arbitrary wire splits and delivers one argument callback immediately before its successful terminal.
    @Test func splitNativeCallDeliversOnceAtTerminal() async throws {
        let arguments = #"{"images":[{"prompt":"A butterfly 🦋 in a forest"}]}"#
        let first = String(arguments.prefix(18)); let last = String(arguments.dropFirst(18))
        let wire = try Self.event(delta: Self.delta(id: "call_1", name: "generate_", arguments: first)) +
            Self.event(delta: Self.delta(name: "images", arguments: last)) +
            Self.event(delta: [:], finish: "tool_calls") + "data: [DONE]\n\n"
        let chunks = ScriptedTransport.chunks(Data(wire.utf8), splitAt: [1, 17, 103, wire.utf8.count - 4])
        let budget = MemoryBudget()
        let observer = ToolRecordingObserver()
        let engine = RequestCoordinator(transport: ScriptedTransport(response: .init(chunks: chunks)), assetTransfer: nil, budget: budget)
        engine.start(handle: Self.handle(), observer: observer)
        #expect(await Self.waitForTerminal(observer))
        #expect(observer.arguments == [arguments])
        #expect(observer.answer.isEmpty)
        #expect(observer.order == ["begin", "tool", "finish"])
        guard case .completed(let reason)? = observer.outcomes.first else { Issue.record("Expected completed image tool"); return }
        #expect(reason == "tool_calls")
        #expect(await budget.reservedBytes == 0)
    }

    /// Preserves the existing rejection when a provider emits tools absent from the captured request.
    @Test func unsolicitedToolRemainsUnsupported() async throws {
        let wire = try Self.event(delta: Self.delta(id: "call_1", name: "generate_images", arguments: "{}"), finish: "tool_calls")
        let observer = ToolRecordingObserver()
        let engine = Self.engine(wire)
        engine.start(handle: Self.handle(advertised: false), observer: observer)
        #expect(await Self.waitForTerminal(observer))
        #expect(observer.arguments.isEmpty)
        guard case .failed(let error)? = observer.outcomes.first else { Issue.record("Expected unsupported tools"); return }
        #expect(error.kind == .transport("unsupported-tools"))
    }

    /// Never authorizes an incomplete stream, a truncated completion, unknown function or malformed JSON object.
    @Test func invalidOrIncompleteCallsNeverReachObserver() async throws {
        for (name, arguments, finish) in [("generate_images", "{}", Optional<String>.none),
                                           ("generate_images", "{}", "length"),
                                           ("delete_chat", "{}", "tool_calls"),
                                           ("generate_images", "{", "tool_calls")] {
            let wire = try Self.event(delta: Self.delta(id: "call_1", name: name, arguments: arguments), finish: finish)
            let observer = ToolRecordingObserver()
            let engine = Self.engine(wire)
            engine.start(handle: Self.handle(), observer: observer)
            #expect(await Self.waitForTerminal(observer))
            #expect(observer.arguments.isEmpty)
            guard case .failed? = observer.outcomes.first else { Issue.record("Invalid call completed"); continue }
        }
    }

    /// Cancels after arguments arrive but before their successful terminal, preventing all tool action delivery.
    @Test func stopBeforeToolTerminalDiscardsArguments() async throws {
        let wire = try Self.event(delta: Self.delta(id: "call_1", name: "generate_images", arguments: "{}"))
        let terminal = try Self.event(delta: [:], finish: "tool_calls")
        let transport = ScriptedTransport(response: .init(chunks: [
            .init(data: Data(wire.utf8)), .init(data: Data(terminal.utf8), delayNanoseconds: 5_000_000_000)
        ]))
        let engine = RequestCoordinator(transport: transport, assetTransfer: nil)
        let observer = ToolRecordingObserver()
        let handle = Self.handle()
        engine.start(handle: handle, observer: observer)
        for _ in 0..<200 {
            if observer.order.contains("begin") { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        engine.cancel(chatID: handle.chatID)
        #expect(await Self.waitForTerminal(observer))
        #expect(observer.arguments.isEmpty)
        guard case .stopped? = observer.outcomes.first else { Issue.record("Expected stopped tool request"); return }
    }

    /// Creates one function delta with the optional streamed fields used by native tool calls.
    private static func delta(id: String? = nil, name: String? = nil, arguments: String) -> [String: JSONValue] {
        var call: [String: JSONValue] = ["index": .number(0)]
        if let id { call["id"] = .string(id); call["type"] = .string("function") }
        var function: [String: JSONValue] = ["arguments": .string(arguments)]
        if let name { function["name"] = .string(name) }
        call["function"] = .object(function)
        return ["tool_calls": .array([.object(call)])]
    }

    /// Serializes an SSE event without relying on manual escaping for tool JSON strings or Unicode.
    private static func event(delta: [String: JSONValue], finish: String? = nil) throws -> String {
        let choice: JSONValue = .object(["index": .number(0), "delta": .object(delta),
                                        "finish_reason": finish.map(JSONValue.string) ?? .null])
        let data = try JsonHelpers.data(from: .object(["choices": .array([choice])]))
        return "data: " + String(decoding: data, as: UTF8.self) + "\n\n"
    }

    /// Builds a native-tool-capable captured request without credentials or live endpoints.
    private static func handle(advertised: Bool = true) -> OperationHandle {
        var body: [String: JSONValue] = ["model": .string("synthetic-model"), "stream": .bool(true), "messages": .array([])]
        if advertised {
            body["tools"] = .array([.object(["type": .string("function"), "function": .object(["name": .string("generate_images")])])])
        }
        let snapshot = RequestSnapshot(id: UUID(), chatID: UUID(), opToken: UUID(), providerID: UUID(), modelID: "synthetic-model",
            baseURL: URL(string: "https://api.example.invalid/v1")!, operationPath: "chat/completions",
            headers: ["Accept": "text/event-stream"], body: body, thoughtProfile: .default,
            timeouts: .init(firstByte: 30, idle: 60, total: 300), createdAt: Date())
        return OperationHandle(opToken: UUID(), generation: 0, chatID: snapshot.chatID, kind: .chat,
                               snapshotID: snapshot.id, targetMessageID: UUID(), snapshot: snapshot)
    }

    /// Creates an engine with an in-memory successful HTTP stream and no asset network access.
    private static func engine(_ wire: String) -> RequestCoordinator {
        RequestCoordinator(transport: ScriptedTransport(response: .init(chunks: [.init(data: Data(wire.utf8))])), assetTransfer: nil)
    }

    /// Gives asynchronous stream delivery a bounded deadline without blocking MainActor callbacks.
    private static func waitForTerminal(_ observer: ToolRecordingObserver) async -> Bool {
        for _ in 0..<500 {
            if !observer.outcomes.isEmpty { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }
}

/// Records the observable ordering of image-tool delivery and normal chat lifecycle callbacks.
@MainActor
private final class ToolRecordingObserver: OperationObserver {
    var arguments: [String] = []
    var outcomes: [OperationOutcome] = []
    var order: [String] = []
    var answer = ""

    /// Records successful HTTP response admission.
    func didBeginStreaming(handle: OperationHandle) { order.append("begin") }
    /// Records visible answer content so tests can detect accidental tool-argument disclosure.
    func didAppend(handle: OperationHandle, thought: String?, answer: String?) { self.answer += answer ?? "" }
    /// Records the app-owned tool callback without executing any image generation.
    func didReceiveImageToolCall(handle: OperationHandle, arguments: String) {
        self.arguments.append(arguments); order.append("tool")
    }
    /// Records one terminal outcome and its ordering relative to the tool callback.
    func didFinish(handle: OperationHandle, outcome: OperationOutcome) { outcomes.append(outcome); order.append("finish") }
}
