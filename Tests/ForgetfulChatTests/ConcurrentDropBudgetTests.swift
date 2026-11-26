// ConcurrentDropBudgetTests.swift — shared-budget admission through ChatsStore.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat

/// Deterministic barrier for pausing attachment reads after their reservations are acquired.
private actor ConcurrentDropReadGate {
    private var expectedArrivals = 0
    private var arrivals = 0
    private var released = true
    private var releaseWaiters: [CheckedContinuation<Void, Never>] = []

    /// Arms the next read wave for the requested number of simultaneous participants.
    func arm(participants: Int) {
        expectedArrivals = participants
        arrivals = 0
        released = false
        releaseWaiters.removeAll()
    }

    /// Records a completed read chunk and waits until the test releases the current wave.
    func pauseAfterChunk() async {
        guard expectedArrivals > 0, !released else { return }
        arrivals += 1
        await withCheckedContinuation { releaseWaiters.append($0) }
    }

    /// Waits up to five seconds for every read in the armed wave to reach the barrier.
    func waitUntilAllArrived() async -> Bool {
        for _ in 0..<100 {
            if arrivals >= expectedArrivals { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return arrivals >= expectedArrivals
    }

    /// Releases all reads currently waiting at the barrier.
    func release() {
        released = true
        let waiters = releaseWaiters
        releaseWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
    }
}

/// In-memory engine implementing the store contract without network or persistence side effects.
@MainActor
private final class ConcurrentDropMemoryEngine: OperationEngine {
    /// Accepts a request without starting external work; attachment tests never send requests.
    func start(handle: OperationHandle, observer: any OperationObserver) {}

    /// Accepts cancellation without external work; attachment tests never start operations.
    func cancel(chatID: UUID) {}
}

/// Exercises concurrent attachment reservations, rejection, chip removal, cancellation and Reset.
@MainActor
struct ConcurrentDropBudgetTests {
    /// Generates a valid two-pixel PNG for deterministic local attachment reads.
    private func png() throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        ))
        for y in 0..<2 {
            for x in 0..<2 {
                bitmap.setColor(NSColor(calibratedRed: 0.1, green: 0.2, blue: 0.8, alpha: 1), atX: x, y: y)
            }
        }
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }

    /// Returns image bytes from a transformed attachment, or nil for any non-image result.
    private func imageBytes(in attachment: ForgetfulChat.Attachment) -> Data? {
        guard case .image(_, let bytes, _) = attachment.kind else { return nil }
        return bytes
    }

    /// Proves four concurrent drops reserve the shared 256 MiB budget and release it through normal, cancel and Reset paths.
    @Test func concurrentDropsUseSharedBudgetAndReleaseOnRemovalCancellationAndReset() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ConcurrentDropBudgetTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let sourcePNG = try png()
        let dropURLs = (1...5).map { root.appendingPathComponent("drop-\($0).png") }
        for url in dropURLs { try sourcePNG.write(to: url) }

        let expected = await AttachmentProcessor().process([dropURLs[0]])
        #expect(expected.rejections.isEmpty)
        let expectedAttachment = try #require(expected.attachments.first)
        let expectedImageBytes = try #require(imageBytes(in: expectedAttachment))
        let oneAttachmentRetainedBytes = Int64(expectedAttachment.fileName.utf8.count + expectedImageBytes.count)
        let outputRetainedBytes = oneAttachmentRetainedBytes * 4
        let oneDropReservationBytes = Int64(Limits.totalAttachmentBytes)
        let fourDropReservationBytes = oneDropReservationBytes * 4
        let retainedBaseline = Int64(Limits.sessionPayloadBudgetBytes) - fourDropReservationBytes - outputRetainedBytes

        let budget = MemoryBudget()
        let gate = ConcurrentDropReadGate()
        let engine = ConcurrentDropMemoryEngine()
        let store = ChatsStore(
            requestBuilding: RequestBuilder(),
            settingsProvider: { AppSettings.initial },
            engine: engine,
            budget: budget,
            attachmentReadChunkObserver: { _ in await gate.pauseAfterChunk() }
        )
        let retainedChatID = store.newChat()
        let dropChatIDs = (0..<4).map { _ in store.newChat() }
        let overBudgetChatID = store.newChat()
        let resetChatID = store.newChat()
        let cancelledChatID = store.newChat()

        let preservedBytes = sourcePNG
        let preserved = ForgetfulChat.Attachment(
            id: UUID(),
            kind: .image(fileName: "preserved.png", bytes: preservedBytes, mime: "image/png"),
            reservedBytes: Int64(preservedBytes.count)
        )
        let preservedRetainedBytes = Int64(preserved.fileName.utf8.count + preservedBytes.count)
        let retainedTextCount = try #require(Int(exactly: retainedBaseline - preservedRetainedBytes))
        store.updateDraft(chatID: retainedChatID) {
            $0.text = String(repeating: "x", count: retainedTextCount)
            $0.attachments = [preserved]
        }
        #expect(await budget.retainedBytes == retainedBaseline)
        #expect(await budget.usedBytes == retainedBaseline)
        #expect(store.memoryBudgetMessage == nil)

        await gate.arm(participants: 4)
        let batchTasks = Array(zip(dropChatIDs, dropURLs.prefix(4))).map { chatID, url in
            Task { @MainActor in await store.attach(chatID: chatID, urls: [url]) }
        }
        let allFourPaused = await gate.waitUntilAllArrived()
        #expect(allFourPaused)
        guard allFourPaused else {
            await gate.release()
            for task in batchTasks { _ = await task.value }
            Issue.record("All four attachment reads must pause after acquiring their reservations.")
            return
        }

        #expect(await budget.reservedBytes == fourDropReservationBytes)
        #expect(await budget.retainedBytes == retainedBaseline)
        #expect(await budget.usedBytes == Int64(Limits.sessionPayloadBudgetBytes) - outputRetainedBytes)

        let rejected = await store.attach(chatID: overBudgetChatID, urls: [dropURLs[4]])
        #expect(rejected.attachments.isEmpty)
        #expect(rejected.rejections.count == 1)
        #expect(store.memoryBudgetMessage != nil)
        #expect(await budget.reservedBytes == fourDropReservationBytes)
        #expect(await budget.usedBytes == Int64(Limits.sessionPayloadBudgetBytes) - outputRetainedBytes)
        let retainedChat = try #require(store.chats.first(where: { $0.id == retainedChatID }))
        #expect(retainedChat.draft.text.utf8.count == retainedTextCount)
        #expect(retainedChat.draft.attachments.contains(where: { $0.id == preserved.id }))

        await gate.release()
        var outcomes: [AttachmentOutcome] = []
        for task in batchTasks { outcomes.append(await task.value) }
        #expect(outcomes.count == 4)
        #expect(outcomes.allSatisfy { $0.attachments.count == 1 && $0.rejections.isEmpty && !$0.wasCancelled })
        for (chatID, outcome) in zip(dropChatIDs, outcomes) {
            guard let attachment = outcome.attachments.first else { continue }
            #expect(imageBytes(in: attachment) == expectedImageBytes)
            let chat = try #require(store.chats.first(where: { $0.id == chatID }))
            #expect(chat.draft.attachments.contains(where: { $0.id == attachment.id }))
        }
        #expect(await budget.reservedBytes == 0)
        let retainedAfterDrops = await budget.retainedBytes
        let usedAfterDrops = await budget.usedBytes
        #expect(retainedAfterDrops == retainedBaseline + outputRetainedBytes)
        #expect(usedAfterDrops == retainedAfterDrops)

        let firstAccepted = try #require(outcomes.first?.attachments.first)
        store.removeAttachment(firstAccepted.id, chatID: dropChatIDs[0])
        #expect(await budget.reservedBytes == 0)
        let retainedAfterRemoval = await budget.retainedBytes
        let usedAfterRemoval = await budget.usedBytes
        #expect(retainedAfterRemoval == retainedAfterDrops - oneAttachmentRetainedBytes)
        #expect(usedAfterRemoval == retainedAfterRemoval)
        #expect(store.chats.first(where: { $0.id == retainedChatID })?.draft.attachments.contains(where: { $0.id == preserved.id }) == true)

        await gate.arm(participants: 1)
        let resetTask = Task { @MainActor in await store.attach(chatID: resetChatID, urls: [dropURLs[0]]) }
        let resetPaused = await gate.waitUntilAllArrived()
        #expect(resetPaused)
        let retainedBeforeReset = await budget.retainedBytes
        #expect(await budget.reservedBytes == oneDropReservationBytes)
        #expect(store.resetChat(chatID: resetChatID))
        #expect(await budget.retainedBytes == retainedBeforeReset)
        await gate.release()
        let resetOutcome = await resetTask.value
        #expect(resetOutcome.attachments.isEmpty)
        #expect(await budget.reservedBytes == 0)
        #expect(await budget.retainedBytes == retainedBeforeReset)
        #expect(await budget.usedBytes == retainedBeforeReset)
        #expect(store.chats.first(where: { $0.id == dropChatIDs[1] })?.draft.attachments.count == 1)

        await gate.arm(participants: 1)
        let cancelledTask = Task { @MainActor in await store.attach(chatID: cancelledChatID, urls: [dropURLs[1]]) }
        let cancellationPaused = await gate.waitUntilAllArrived()
        #expect(cancellationPaused)
        let retainedBeforeCancellation = await budget.retainedBytes
        #expect(await budget.reservedBytes == oneDropReservationBytes)
        cancelledTask.cancel()
        await gate.release()
        let cancelledOutcome = await cancelledTask.value
        #expect(cancelledOutcome.wasCancelled)
        #expect(cancelledOutcome.attachments.isEmpty)
        #expect(await budget.reservedBytes == 0)
        #expect(await budget.retainedBytes == retainedBeforeCancellation)
        #expect(await budget.usedBytes == retainedBeforeCancellation)
    }
}
