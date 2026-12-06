// AudioImageMemoryTests.swift — production audio/image reservation overlap at the default 256 MiB session allowance.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Holds actual provider requests so both admission orders, playback and cancellation can be exercised deterministically.
@MainActor
struct AudioImageMemoryTests {
    /// Image generation admits speech synthesis and playback, and playback admits a returned image, in both start orders.
    @Test func audioAndImagesCoexistWithinDefaultBudget() async throws {
        for imageFirst in [true, false] { try await exercise(imageFirst: imageFirst, cancel: false) }
    }

    /// Stopping both admitted operations releases all leases while keeping unrelated retained content accounted.
    @Test func parallelCancellationReleasesEveryReservation() async throws {
        try await exercise(imageFirst: true, cancel: true)
    }

    /// Failed audio growth preserves its old valid token, and stale tokens cannot release a resized lease.
    @Test func audioLeaseResizeIsAtomicAndBounded() async throws {
        let budget = MemoryBudget()
        let original = try await budget.reserveAudioOperation(bytes: 16 * 1024 * 1024)
        let other = try await budget.reserveOperationPeak(bytes: 170 * 1024 * 1024)
        do {
            _ = try await budget.resizeAudioOperation(original, to: Int64(AudioLimits.operationPeakMaxBytes))
            Issue.record("Growth beyond the shared budget must fail")
        } catch { #expect(error as? BudgetError == .overBudget) }
        #expect(await budget.reservedBytes == 186 * 1024 * 1024)
        await budget.release(other)
        let resized = try await budget.resizeAudioOperation(original, to: Int64(AudioLimits.operationPeakMaxBytes))
        await budget.release(original)
        #expect(await budget.reservedBytes == Int64(AudioLimits.operationPeakMaxBytes))
        do {
            _ = try await budget.resizeAudioOperation(resized, to: Int64(AudioLimits.operationPeakMaxBytes) + 1)
            Issue.record("The audio category ceiling must still apply")
        } catch { #expect(error as? BudgetError == .overReservation) }
        budget.setLimit(bytes: 64 * 1024 * 1024)
        let smaller = try await budget.resizeAudioOperation(resized, to: 16 * 1024 * 1024)
        await budget.release(smaller)
        #expect(await budget.reservedBytes == 0)
    }

    /// Uses production clients and a held playback seam without a microphone, disk staging or external service.
    private func exercise(imageFirst: Bool, cancel: Bool) async throws {
        let budget = MemoryBudget()
        let retained = Int64(10 * 1024 * 1024)
        #expect(budget.replaceRetainedPayloadBytes(retained))
        let transport = ParallelMemoryTransport()
        let playback = ParallelMemoryPlayback()
        let audio = AudioController(client: AudioProviderClient(transport: transport, budget: budget),
                                    playback: playback, budget: budget)
        let engine = RequestCoordinator(transport: transport, assetTransfer: nil, budget: budget)
        let settings = LocalProviderPresets.settings
        let snapshot = try RequestBuilder().buildImageRequest(chatID: UUID(), prompt: "Synthetic blue square",
            size: "512x512", imageProvider: LocalProviderPresets.zImage, settings: settings)
        let handle = OperationHandle(opToken: snapshot.opToken, generation: 0, chatID: snapshot.chatID,
            kind: .image, snapshotID: snapshot.id, targetMessageID: UUID(), snapshot: snapshot)
        let observer = ParallelMemoryObserver()
        var provider = AudioProviderConfig(kind: .tts)
        provider.baseURL = "https://audio.example.invalid/v1"
        provider.modelID = "synthetic-tts"
        let chatID = UUID()
        defer { audio.stop(chatID: chatID); engine.cancel(chatID: handle.chatID) }
        if imageFirst {
            engine.start(handle: handle, observer: observer)
            try await waitUntil { transport.hasRequest(ending: "images/generations") }
        }
        audio.speak(text: "Synthetic speech.", chatID: chatID, messageID: UUID(), provider: provider, networkingEnabled: true)
        try await waitUntil { transport.hasRequest(ending: "audio/speech") }
        if !imageFirst {
            engine.start(handle: handle, observer: observer)
            try await waitUntil { transport.hasRequest(ending: "images/generations") }
        }
        #expect(audio.status.failureMessage == nil)
        // Network phase must not also retain a 96 MiB playback reservation.
        #expect(await budget.usedBytes < 200 * 1024 * 1024)
        if cancel {
            audio.stop(chatID: chatID)
            engine.cancel(chatID: handle.chatID)
        } else {
            transport.finish(ending: "audio/speech", body: Data([1, 2, 3, 4]))
            try await waitUntil { playback.isPlaying }
            #expect(audio.status.failureMessage == nil)
            let png = try image()
            let response = try JSONSerialization.data(withJSONObject: ["type": "image", "data": png.base64EncodedString()])
            transport.finish(ending: "images/generations", body: response)
            try await waitUntil { observer.outcome != nil }
            guard case .completedImage? = observer.outcome else {
                Issue.record("Image decode failed while production audio playback held its bounded lease")
                audio.stop(chatID: chatID)
                return
            }
            #expect(playback.isPlaying)
            #expect(await budget.usedBytes <= budget.limitBytes)
            playback.finish()
            try await waitUntil { audio.status == .idle }
        }
        for _ in 0..<300 {
            if await budget.reservedBytes == 0 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await budget.reservedBytes == 0)
        #expect(await budget.retainedBytes == retained)
    }

    /// Bounds lifecycle waits so an admission failure cannot silently turn into an endless test.
    private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
        for _ in 0..<300 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw ParallelMemoryFailure.timedOut
    }

    /// Creates a compact 1024px source to prove provider upscaling also decodes during playback.
    private func image() throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.bitmapData?.initialize(repeating: 0, count: bitmap.bytesPerRow * bitmap.pixelsHigh)
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }
}

/// Fixed lifecycle timeout used only by this synthetic fixture.
private enum ParallelMemoryFailure: Error { case timedOut }

/// Thread-safe held response transport, keyed by the request operation path.
private final class ParallelMemoryTransport: StreamTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var handles: [String: ParallelMemoryHandle] = [:]
    /// Admits one held operation and emits successful headers without returning a body yet.
    func start(_ request: StreamRequest) -> any StreamHandle {
        let handle = ParallelMemoryHandle()
        lock.lock(); handles[request.url.path] = handle; lock.unlock()
        handle.continuation.yield(.headers(status: 200, headers: [:]))
        return handle
    }
    /// Reports admission without reading request bodies or credentials.
    func hasRequest(ending suffix: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return handles.keys.contains { $0.hasSuffix(suffix) }
    }
    /// Completes one admitted request using bounded synthetic response bytes.
    func finish(ending suffix: String, body: Data) {
        lock.lock(); let handle = handles.first { $0.key.hasSuffix(suffix) }?.value; lock.unlock()
        handle?.continuation.yield(.bytes(body))
        handle?.continuation.yield(.eof)
        handle?.continuation.finish()
    }
}

/// Owns a held event continuation; cancellation terminates it without delayed network work.
private final class ParallelMemoryHandle: StreamHandle, @unchecked Sendable {
    let events: AsyncThrowingStream<StreamEvent, any Error>
    let continuation: AsyncThrowingStream<StreamEvent, any Error>.Continuation
    /// Installs the continuation synchronously before the production consumer can start.
    init() {
        var installed: AsyncThrowingStream<StreamEvent, any Error>.Continuation!
        events = AsyncThrowingStream { installed = $0 }
        continuation = installed
    }
    /// Ends the held operation once; repeated stream termination is harmless.
    func cancel() { continuation.finish(throwing: CancellationError()) }
}

/// Holds playback while image allocation runs, without decoding or playing fixture noise.
@MainActor private final class ParallelMemoryPlayback: AudioPlaybackManaging {
    private var continuation: CheckedContinuation<Void, any Error>?
    var isPlaying: Bool { continuation != nil }
    /// Suspends the production audio workflow at its playback phase.
    func play(data: Data) async throws {
        try await withCheckedThrowingContinuation { continuation = $0 }
    }
    /// Finishes playback successfully and releases its waiter once.
    func finish() {
        let current = continuation; continuation = nil; current?.resume()
    }
    /// Cancels playback and releases its waiter once.
    func stop() {
        let current = continuation; continuation = nil; current?.resume(throwing: CancellationError())
    }
}

/// Captures the real coordinator's terminal outcome for image admission and decode assertions.
@MainActor private final class ParallelMemoryObserver: OperationObserver {
    var outcome: OperationOutcome?
    /// Requires no UI state for a held image request.
    func didBeginStreaming(handle: OperationHandle) {}
    /// Image-only fixtures do not append assistant text.
    func didAppend(handle: OperationHandle, thought: String?, answer: String?) {}
    /// Stores one terminal result without persisting response bytes.
    func didFinish(handle: OperationHandle, outcome: OperationOutcome) { self.outcome = outcome }
}
