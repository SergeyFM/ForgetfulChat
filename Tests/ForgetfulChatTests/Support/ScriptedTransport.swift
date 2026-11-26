// ScriptedTransport.swift — deterministic replay of bounded stream events for coordinator tests.
// Its pump mirrors the eager StreamTransport contract while preserving caller-selected byte boundaries.
import Foundation
@testable import ForgetfulChat

/// One delivered byte fragment and its optional delay before emission.
struct CoordinatorScriptedChunk: Sendable {
    let data: Data
    let delayNanoseconds: UInt64

    /// Creates a scripted fragment with no delay unless one is explicitly requested.
    init(data: Data, delayNanoseconds: UInt64 = 0) {
        self.data = data
        self.delayNanoseconds = delayNanoseconds
    }
}

/// One synthetic response, including an optional erased transport-boundary error.
struct CoordinatorScriptedResponse: @unchecked Sendable {
    let status: Int
    let chunks: [CoordinatorScriptedChunk]
    let terminalError: (any Error)?

    /// Defines the status, arbitrary chunks and terminal result replayed by a handle.
    init(status: Int = 200, chunks: [CoordinatorScriptedChunk], terminalError: (any Error)? = nil) {
        self.status = status
        self.chunks = chunks
        self.terminalError = terminalError
    }
}

/// Thread-safe state for one scripted stream pump and its exactly-once terminal signal.
private final class ScriptedStreamState: @unchecked Sendable {
    private let lock = NSRecursiveLock()
    private var continuation: AsyncThrowingStream<StreamEvent, any Error>.Continuation?
    private var pump: Task<Void, Never>?
    private var cancelled = false
    private var finished = false

    /// Installs the stream continuation before the eager pump begins.
    func install(_ continuation: AsyncThrowingStream<StreamEvent, any Error>.Continuation) {
        lock.lock(); self.continuation = continuation; lock.unlock()
    }

    /// Stores the producer task and propagates cancellation that raced its installation.
    func install(_ task: Task<Void, Never>) {
        lock.lock()
        pump = task
        let shouldCancel = cancelled
        lock.unlock()
        if shouldCancel { task.cancel() }
    }

    /// Replays headers, byte fragments and one EOF or configured error.
    func run(_ response: CoordinatorScriptedResponse) async {
        guard yield(.headers(status: response.status, headers: ["content-type": "application/json"])) else {
            finish(throwing: TransportError.cancelled)
            return
        }
        for chunk in response.chunks {
            if Task.isCancelled { finish(throwing: TransportError.cancelled); return }
            if chunk.delayNanoseconds > 0 {
                do { try await Task.sleep(nanoseconds: chunk.delayNanoseconds) }
                catch { finish(throwing: TransportError.cancelled); return }
            }
            guard yield(.bytes(chunk.data)) else {
                finish(throwing: TransportError.cancelled)
                return
            }
        }
        if let error = response.terminalError { finish(throwing: error) }
        else if yield(.eof) { finish() }
        else { finish(throwing: TransportError.cancelled) }
    }

    /// Yields one event unless cancellation or another terminal transition already won.
    private func yield(_ event: StreamEvent) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !finished, !cancelled, let continuation else { return false }
        if case .terminated = continuation.yield(event) { return false }
        return true
    }

    /// Finishes once with an optional arbitrary error.
    private func finish(throwing error: (any Error)? = nil) {
        lock.lock()
        guard !finished else { lock.unlock(); return }
        finished = true
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        if let error { continuation?.finish(throwing: error) }
        else { continuation?.finish() }
    }

    /// Marks the stream cancelled, interrupts its delay and finishes promptly.
    func cancel() {
        lock.lock()
        cancelled = true
        let pump = self.pump
        lock.unlock()
        pump?.cancel()
        finish(throwing: TransportError.cancelled)
    }
}

/// StreamHandle exposing the scripted event sequence and idempotent cancellation.
private final class ScriptedHandle: StreamHandle, @unchecked Sendable {
    let events: AsyncThrowingStream<StreamEvent, any Error>
    private let state = ScriptedStreamState()

    /// Creates an eager buffered stream and starts the response pump immediately.
    init(response: CoordinatorScriptedResponse) {
        let (stream, continuation) = AsyncThrowingStream<StreamEvent, any Error>.makeStream()
        events = stream
        state.install(continuation)
        continuation.onTermination = { @Sendable termination in
            if case .cancelled = termination { self.state.cancel() }
        }
        let pump = Task { await state.run(response) }
        state.install(pump)
    }

    /// Cancels the producer and emits its terminal cancellation at most once.
    func cancel() { state.cancel() }
}

/// A replayable StreamTransport that records requests and returns one fixed response per start.
final class ScriptedTransport: StreamTransport, @unchecked Sendable {
    private let response: CoordinatorScriptedResponse
    private let lock = NSLock()
    private var recordedRequests: [StreamRequest] = []

    /// Initializes a transport that replays the supplied response for every request.
    init(response: CoordinatorScriptedResponse) { self.response = response }

    /// Returns every request in start order for observable contract assertions.
    var requests: [StreamRequest] {
        lock.lock(); defer { lock.unlock() }
        return recordedRequests
    }

    /// Records the request and eagerly creates its scripted stream handle.
    func start(_ request: StreamRequest) -> any StreamHandle {
        lock.lock(); recordedRequests.append(request); lock.unlock()
        return ScriptedHandle(response: response)
    }

    /// Splits bytes at validated offsets so tests can cut UTF-8, JSON and SSE delimiters arbitrarily.
    static func chunks(_ data: Data, splitAt offsets: [Int], delayNanoseconds: UInt64 = 0) -> [CoordinatorScriptedChunk] {
        let boundaries = Array(Set(offsets.filter { $0 > 0 && $0 < data.count })).sorted()
        var chunks: [CoordinatorScriptedChunk] = []
        var start = 0
        for end in boundaries + [data.count] {
            chunks.append(CoordinatorScriptedChunk(data: data.subdata(in: start..<end), delayNanoseconds: delayNanoseconds))
            start = end
        }
        return chunks
    }
}
