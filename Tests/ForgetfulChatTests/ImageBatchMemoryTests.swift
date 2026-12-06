// ImageBatchMemoryTests.swift — admission after retained images and decoder enforcement of reserved pixel capacity.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat

/// Exercises the production coordinator with retained content that exhausted the former global-max image reservation.
@MainActor
struct ImageBatchMemoryTests {
    /// A configured 512px request can run with prior retained images without raising the 256MiB session ceiling.
    @Test func imageRequestAdmitsAfterRetainedPayload() async throws {
        let budget = MemoryBudget()
        let retained = Int64(16 * 1024 * 1024)
        #expect(budget.replaceRetainedPayloadBytes(retained))
        let bytes = try png()
        let response = try JSONSerialization.data(withJSONObject: ["images": [bytes.base64EncodedString()]])
        let transport = ScriptedTransport(response: .init(chunks: [.init(data: response)]))
        let engine = RequestCoordinator(transport: transport, assetTransfer: nil, budget: budget)
        let settings = LocalProviderPresets.settings
        let provider = try #require(settings.imageProvider)
        let snapshot = try RequestBuilder().buildImageRequest(chatID: UUID(), prompt: "Synthetic butterfly",
            size: "512x512", imageProvider: provider, settings: settings)
        let handle = OperationHandle(opToken: snapshot.opToken, generation: 0, chatID: snapshot.chatID,
            kind: .image, snapshotID: snapshot.id, targetMessageID: UUID(), snapshot: snapshot)
        let observer = ImageMemoryObserver()
        engine.start(handle: handle, observer: observer)
        for _ in 0..<200 {
            let reserved = await budget.reservedBytes
            if observer.outcome != nil && reserved == 0 { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        guard case .completedImage(let result)? = observer.outcome else {
            Issue.record("Retained images prevented a safe small-image request")
            return
        }
        #expect(result == bytes)
        #expect(transport.requests.count == 1)
        #expect(await budget.retainedBytes == retained)
        #expect(await budget.reservedBytes == 0)
    }

    /// A provider may return more pixels than requested without violating the available decode reservation.
    @Test func providerDimensionsCanExceedRequestedSize() async throws {
        let bytes = try png(width: 128)
        let response = try JSONSerialization.data(withJSONObject: ["type": "image", "data": bytes.base64EncodedString()])
        let transport = ScriptedTransport(response: .init(chunks: [.init(data: response)]))
        let budget = MemoryBudget()
        let engine = RequestCoordinator(transport: transport, assetTransfer: nil, budget: budget)
        var settings = LocalProviderPresets.settings
        var provider = LocalProviderPresets.zImage
        provider.resolutionStep = 1
        provider.defaultSize = "64x64"
        settings.imageProvider = provider
        settings.additionalImageProviders = []
        settings.defaultImageProviderID = provider.id
        let snapshot = try RequestBuilder().buildImageRequest(chatID: UUID(), prompt: "Synthetic larger output",
            size: "64x64", imageProvider: provider, settings: settings)
        let observer = ImageMemoryObserver()
        let handle = OperationHandle(opToken: snapshot.opToken, generation: 0, chatID: snapshot.chatID,
            kind: .image, snapshotID: snapshot.id, targetMessageID: UUID(), snapshot: snapshot)
        engine.start(handle: handle, observer: observer)
        for _ in 0..<200 {
            let reserved = await budget.reservedBytes
            if observer.outcome != nil && reserved == 0 { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        guard case .completedImage(let result)? = observer.outcome else {
            Issue.record("A larger-than-requested output within safe capacity must decode")
            return
        }
        #expect(result == bytes)
        #expect(await budget.reservedBytes == 0)
    }

    /// Pixel capacity is checked against source metadata before materialization, including an insufficient capacity.
    @Test func decodingEnforcesReservedPixelCapacity() throws {
        let bytes = try png()
        #expect(throws: ImageDecodeError.oversized) { try ImageDecoding.decode(bytes, maxPixels: 15) }
        #expect(try ImageDecoding.decode(bytes, maxPixels: 16).pixelWidth == 4)
    }

    /// Generates only a tiny synthetic fixture in RAM.
    private func png(width: Int = 4) throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: width,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        for y in 0..<width { for x in 0..<width { bitmap.setColor(.blue, atX: x, y: y) } }
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }
}

/// Captures exactly the terminal image outcome while production decoding and accounting run normally.
@MainActor private final class ImageMemoryObserver: OperationObserver {
    var outcome: OperationOutcome?
    /// Requires no visible streaming state for this image-only observer.
    func didBeginStreaming(handle: OperationHandle) {}
    /// Image requests do not append text fragments.
    func didAppend(handle: OperationHandle, thought: String?, answer: String?) {}
    /// Retains the bounded terminal result so the test can inspect admission and release.
    func didFinish(handle: OperationHandle, outcome: OperationOutcome) { self.outcome = outcome }
}
