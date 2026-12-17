// AttachmentProcessorTests.swift — synthetic conformance tests for bounded attachment intake.
import AppKit
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import Testing
@testable import ForgetfulChat

/// Counts bounded-read callbacks so tests can prove metadata-only paths never read payload bytes.
private actor ReadChunkCounter {
    private var count = 0

    /// Records one completed source-read chunk.
    func record() { count += 1 }

    /// Returns the number of chunks observed so far.
    func value() -> Int { count }
}

/// Pauses the first read callback until a test cancels or mutates the source deterministically.
private actor ReadPause {
    private var hasEntered = false
    private var isReleased = false
    private var releaseWaiters: [CheckedContinuation<Void, Never>] = []

    /// Signals first entry and suspends the processor until `release` is called.
    func pauseAfterChunk() async {
        hasEntered = true
        guard !isReleased else { return }
        await withCheckedContinuation { releaseWaiters.append($0) }
    }

    /// Waits up to five seconds for the first completed read chunk, returning whether it occurred.
    func waitUntilEntered() async -> Bool {
        for _ in 0..<100 {
            if hasEntered { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return hasEntered
    }

    /// Resumes all processor callbacks waiting at the read boundary.
    func release() {
        isReleased = true
        let waiters = releaseWaiters
        releaseWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
    }
}

/// Exercises ATT-01..06 processor contracts using generated, private-free local fixtures.
@MainActor
struct AttachmentProcessorTests {
    /// Re-encodes PNG/JPEG inputs, reports actual output MIME, strips metadata, and bounds dimensions.
    @Test func transformsSupportedImagesAndReportsOutputMIME() async throws {
        let root = try Self.makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let image = try #require(Self.bitmap(width: 2400, height: 900, red: 0.8, green: 0.1, blue: 0.2))
        let png = try Self.encode(image, type: "public.png")
        let jpeg = try Self.encode(image, type: "public.jpeg", properties: [
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "synthetic marker"]
        ])
        let pngURL = root.appendingPathComponent("input.png")
        let jpegURL = root.appendingPathComponent("input.jpg")
        try png.write(to: pngURL)
        try jpeg.write(to: jpegURL)

        let result = await AttachmentProcessor().process([pngURL, jpegURL])
        #expect(result.rejections.isEmpty)
        #expect(result.attachments.count == 2)
        #expect(result.attachments.first?.photoCaption == "input.png (2400x900 -> 2048x768)")
        let settings = LocalProviderPresets.settings
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: PhotoAdmissionEngine())
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "Describe"; $0.attachments = result.attachments }
        try #require(store.send(chatID: id) == .started)
        let photos = try #require(store.chats.first?.messages.first?.photos)
        #expect(photos.map(\.photoCaption) == ["input.png (2400x900 -> 768x288)", "input.jpg (2400x900 -> 768x288)"])
        #expect(photos.first?.photoData == result.attachments.first?.photoData)
        let html = String(decoding: try ChatHTMLExporter.data(for: store.chats[0]), as: UTF8.self)
        #expect(html.contains("input.png (2400x900 -&gt; 768x288)"))
        store.stop(chatID: id)
        for (attachment, expectedMIME) in zip(result.attachments, ["image/png", "image/jpeg"]) {
            guard case .image(_, let bytes, let mime) = attachment.kind else {
                Issue.record("An image input did not produce an image payload.")
                continue
            }
            #expect(mime == expectedMIME)
            let source = try #require(CGImageSourceCreateWithData(bytes as CFData, nil))
            let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
            let width = try #require(properties[kCGImagePropertyPixelWidth] as? Int)
            let height = try #require(properties[kCGImagePropertyPixelHeight] as? Int)
            #expect(width <= Limits.transformedImageMaxPixelSide)
            #expect(height <= Limits.transformedImageMaxPixelSide)
            let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
            #expect(exif?[kCGImagePropertyExifUserComment] == nil)
        }
        guard case .image(_, let jpegBytes, _) = result.attachments[1].kind else { return }
        let jpegSource = try #require(CGImageSourceCreateWithData(jpegBytes as CFData, nil))
        let jpegProperties = try #require(CGImageSourceCopyPropertiesAtIndex(jpegSource, 0, nil) as? [CFString: Any])
        let jpegExif = jpegProperties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        #expect(jpegExif?[kCGImagePropertyExifUserComment] == nil)
    }

    /// Converts GIF input to the first frame only and handles WebP/HEIC formats when local ImageIO can produce fixtures.
    @Test func convertsGIFAndAvailableWebPAndHEICInputs() async throws {
        let root = try Self.makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let red = try #require(Self.bitmap(width: 2, height: 2, red: 1, green: 0, blue: 0))
        let blue = try #require(Self.bitmap(width: 2, height: 2, red: 0, green: 0, blue: 1))
        let gif = try Self.animatedGIF([red, blue])
        let gifURL = root.appendingPathComponent("frames.gif")
        try gif.write(to: gifURL)

        let webpURL = root.appendingPathComponent("sample.webp")
        let webp = try #require(Self.tinyWebP())
        try webp.write(to: webpURL)
        let heicURL = root.appendingPathComponent("sample.heic")
        let heic = Self.heic(from: red)
        if let heic { try heic.write(to: heicURL) }

        var urls = [gifURL, webpURL]
        if heic != nil { urls.append(heicURL) }
        let result = await AttachmentProcessor().process(urls)
        #expect(result.rejections.isEmpty)
        #expect(result.attachments.count == urls.count)
        guard case .image(_, let gifOutput, let gifMIME) = result.attachments[0].kind else {
            Issue.record("GIF input did not produce an image payload.")
            return
        }
        #expect(gifMIME == "image/png")
        let gifOutputSource = try #require(CGImageSourceCreateWithData(gifOutput as CFData, nil))
        let gifOutputImage = try #require(CGImageSourceCreateImageAtIndex(gifOutputSource, 0, nil))
        let gifPixel = try #require(NSBitmapImageRep(cgImage: gifOutputImage).colorAt(x: 0, y: 0))
        #expect(gifPixel.redComponent > gifPixel.blueComponent)

        for attachment in result.attachments.dropFirst() {
            guard case .image(_, let bytes, let mime) = attachment.kind else {
                Issue.record("A supported image input did not produce an image payload.")
                continue
            }
            let source = try #require(CGImageSourceCreateWithData(bytes as CFData, nil))
            let outputType = try #require(CGImageSourceGetType(source) as String?)
            #expect(Self.mimeForOutputType(outputType) == mime)
        }
        if let heic {
            #expect(heic.starts(with: [0x00, 0x00, 0x00]))
            guard case .image(_, let heicOutput, let heicMIME) = result.attachments[2].kind else { return }
            #expect(heicMIME == "image/png")
            #expect(heicOutput.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        }
    }

    /// Rejects oversized image metadata before reading source bytes or invoking ImageIO decode.
    @Test func rejectsImageAboveSourceByteLimitBeforeRead() async throws {
        let root = try Self.makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("oversized.png")
        try Self.createSparseFile(at: url, size: Int64(Limits.rawImageMaxBytes) + 1)
        let observedChunks = ReadChunkCounter()
        let processor = AttachmentProcessor(afterReadChunk: { _ in await observedChunks.record() })

        let result = await processor.process([url])
        #expect(result.attachments.isEmpty)
        #expect(result.rejections.count == 1)
        #expect(result.rejections[0].reason == "The image source exceeds 20 MiB.")
        #expect(await observedChunks.value() == 0)
    }

    /// Rejects structurally valid images whose decoded source pixel count exceeds 20 megapixels.
    @Test func rejectsImageAboveDecodedPixelLimit() async throws {
        let root = try Self.makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let png = try Self.grayscalePNG(width: 5000, height: 4001)
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        #expect(CGImageSourceGetStatus(source) == .statusComplete)
        let url = root.appendingPathComponent("too-many-pixels.png")
        try png.write(to: url)

        let result = await AttachmentProcessor().process([url])
        #expect(result.attachments.isEmpty)
        #expect(result.rejections.count == 1)
        #expect(result.rejections[0].reason == "The image dimensions exceed the supported limit.")
    }

    /// Enforces the 10/11 attachment boundary and 40 MiB aggregate using metadata while retaining prior accepts.
    @Test func enforcesCountAndAggregateBoundaries() async throws {
        let root = try Self.makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let countURLs = try (0..<11).map { index -> URL in
            let url = root.appendingPathComponent("count-\(index).zip")
            try Data([UInt8(index)]).write(to: url)
            return url
        }
        let countResult = await AttachmentProcessor().process(countURLs)
        #expect(countResult.attachments.count == Limits.maxAttachments)
        #expect(countResult.rejections.count == 1)
        #expect(countResult.rejections[0].reason == "The attachment count limit is reached.")

        let first = root.appendingPathComponent("thirty.zip")
        let second = root.appendingPathComponent("ten.zip")
        let excess = root.appendingPathComponent("one-byte.zip")
        try Self.createSparseFile(at: first, size: 30 * 1024 * 1024)
        try Self.createSparseFile(at: second, size: 10 * 1024 * 1024)
        try Data([0x7F]).write(to: excess)
        let aggregateResult = await AttachmentProcessor().process([first, second, excess])
        let reservedBytes = aggregateResult.attachments.map { $0.reservedBytes }
        #expect(reservedBytes.count == 2)
        #expect(reservedBytes[0] == Int64(30 * 1024 * 1024))
        #expect(reservedBytes[1] == Int64(10 * 1024 * 1024))
        #expect(aggregateResult.rejections.count == 1)
        #expect(aggregateResult.rejections[0].reason == "The aggregate attachment limit is reached.")
    }

    /// Strips a UTF-8 BOM and truncates before a split multibyte scalar at exactly the 512 KiB read boundary.
    @Test func stripsBOMAndTruncatesOnUTF8Boundary() async throws {
        let root = try Self.makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let bomURL = root.appendingPathComponent("bom.txt")
        try Data([0xEF, 0xBB, 0xBF] + Array("hello".utf8)).write(to: bomURL)
        let boundaryURL = root.appendingPathComponent("boundary.txt")
        var boundaryBytes = Data(repeating: 0x61, count: Limits.textAttachmentReadBytes - 1)
        boundaryBytes.append(contentsOf: [0xE2, 0x82, 0xAC])
        boundaryBytes.append(contentsOf: Data("after-boundary".utf8))
        try boundaryBytes.write(to: boundaryURL)

        let result = await AttachmentProcessor().process([bomURL, boundaryURL])
        #expect(result.rejections.isEmpty)
        #expect(result.attachments.count == 2)
        guard case .text(_, let bomText, let bomTruncated) = result.attachments[0].kind,
              case .text(_, let boundaryText, let boundaryTruncated) = result.attachments[1].kind else {
            Issue.record("Text inputs did not produce text payloads.")
            return
        }
        #expect(bomText == "hello")
        #expect(!bomTruncated)
        #expect(boundaryText.utf8.count == Limits.textAttachmentReadBytes - 1)
        #expect(boundaryText.hasSuffix("a"))
        #expect(!boundaryText.contains("€"))
        #expect(boundaryTruncated)
    }

    /// Rejects malformed known text and preserves exact base64 for a small binary source.
    @Test func rejectsInvalidKnownTextAndEncodesSmallBinaryExactly() async throws {
        let root = try Self.makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let invalidText = root.appendingPathComponent("invalid.json")
        let binary = root.appendingPathComponent("small.zip")
        try Data([0x7B, 0xFF, 0x7D]).write(to: invalidText)
        let binaryBytes = Data([0x00, 0x01, 0x7F, 0x80, 0xFF])
        try binaryBytes.write(to: binary)

        let result = await AttachmentProcessor().process([invalidText, binary])
        #expect(result.attachments.count == 1)
        #expect(result.rejections.count == 1)
        #expect(result.rejections[0].reason == "The text file is not valid UTF-8.")
        guard case .binary(_, let encoded) = result.attachments[0].kind else {
            Issue.record("The small binary did not produce a base64 payload.")
            return
        }
        #expect(encoded == binaryBytes.base64EncodedString())
    }

    /// Converts binary sources above 1 MiB to a metadata-only note without reading file content.
    @Test func notesOversizedBinaryWithoutReadingContents() async throws {
        let root = try Self.makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let sourceBytes = Int64(Limits.binaryInlineMaxBytes + 37)
        let url = root.appendingPathComponent("large.zip")
        try Self.createSparseFile(at: url, size: sourceBytes)
        let observedChunks = ReadChunkCounter()
        let processor = AttachmentProcessor(afterReadChunk: { _ in await observedChunks.record() })

        let result = await processor.process([url])
        #expect(result.rejections.isEmpty)
        #expect(await observedChunks.value() == 0)
        guard case .note(let fileName, let sizeBytes) = try #require(result.attachments.first).kind else {
            Issue.record("The oversized binary did not produce a metadata note.")
            return
        }
        #expect(fileName == "large.zip")
        #expect(sizeBytes == sourceBytes)
    }

    /// Rejects directories, package directories, symbolic links, unreadable files, and unsupported suffixes safely.
    @Test func rejectsUnsafeAndUnsupportedSourcesWithSanitizedReasons() async throws {
        let root = try Self.makeDirectory()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: root.appendingPathComponent("unreadable.txt").path)
            try? FileManager.default.removeItem(at: root)
        }
        let directory = root.appendingPathComponent("folder")
        let package = root.appendingPathComponent("Example.app")
        let readable = root.appendingPathComponent("target.zip")
        let symlink = root.appendingPathComponent("linked.zip")
        let unreadable = root.appendingPathComponent("unreadable.txt")
        let unsupported = root.appendingPathComponent("program.exe")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: false)
        try Data([1]).write(to: readable)
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: readable)
        try Data("private-free".utf8).write(to: unreadable)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: unreadable.path)
        try Data([1]).write(to: unsupported)

        let result = await AttachmentProcessor().process([directory, package, symlink, unreadable, unsupported])
        #expect(result.attachments.isEmpty)
        #expect(result.rejections.count == 5)
        for rejection in result.rejections {
            #expect(!rejection.fileName.contains("/"))
            #expect(!rejection.fileName.contains("\\\\"))
            #expect(!rejection.reason.contains("/"))
            #expect(!rejection.reason.localizedCaseInsensitiveContains("home/"))
            #expect(!rejection.reason.localizedCaseInsensitiveContains("users/"))
        }
        #expect(result.rejections.map(\.reason).contains("This item is not a regular file."))
        #expect(result.rejections.map(\.reason).contains("The file could not be read."))
        #expect(result.rejections.map(\.reason).contains("This file type is not supported."))
    }

    /// Detects an in-place source mutation during a bounded read and returns no partially processed attachment.
    @Test func rejectsFileMutatedDuringRead() async throws {
        let root = try Self.makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("changing.zip")
        try Data(repeating: 0x41, count: 256 * 1024).write(to: url)
        let processor = AttachmentProcessor(afterReadChunk: { readCount in
            guard readCount == 64 * 1024,
                  let handle = try? FileHandle(forWritingTo: url) else { return }
            try? handle.seek(toOffset: 0)
            try? handle.write(contentsOf: Data([0x42]))
            try? handle.close()
        })

        let result = await processor.process([url])
        #expect(result.attachments.isEmpty)
        #expect(result.rejections.count == 1)
        #expect(result.rejections[0].reason == "The file changed while it was being read.")
    }

    /// Honors cancellation before admission and during a paused read without publishing partial payloads.
    @Test func cancelsBeforeAdmissionAndDuringRead() async throws {
        let root = try Self.makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let beforeURL = root.appendingPathComponent("before.txt")
        try Data("not admitted".utf8).write(to: beforeURL)
        let alreadyCancelled = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return await AttachmentProcessor().process([beforeURL])
        }.value
        #expect(alreadyCancelled.wasCancelled)
        #expect(alreadyCancelled.attachments.isEmpty)

        let duringURL = root.appendingPathComponent("during.txt")
        try Data(repeating: 0x61, count: Limits.textAttachmentReadBytes).write(to: duringURL)
        let pause = ReadPause()
        let processor = AttachmentProcessor(afterReadChunk: { _ in await pause.pauseAfterChunk() })
        let task = Task.detached { await processor.process([duringURL]) }
        let didEnterRead = await pause.waitUntilEntered()
        #expect(didEnterRead)
        task.cancel()
        await pause.release()
        let cancelledDuringRead = await task.value
        #expect(cancelledDuringRead.wasCancelled)
        #expect(cancelledDuringRead.attachments.isEmpty)
    }

    /// Leaves the selected source as the only directory entry, proving no processor-side staging file was created.
    @Test func usesNoDiskStaging() async throws {
        let root = try Self.makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("source.txt")
        try Data("source content".utf8).write(to: url)
        let entriesBefore = try FileManager.default.contentsOfDirectory(atPath: root.path)

        let result = await AttachmentProcessor().process([url])
        let entriesAfter = try FileManager.default.contentsOfDirectory(atPath: root.path)
        #expect(result.attachments.count == 1)
        #expect(entriesAfter == entriesBefore)
    }

    /// Validates exact base64 expansion, request-body boundary behavior, and overflow failure.
    @Test func validatesEncodedRequestCapacityWithOverflowSafeBase64Length() {
        let groups = Int64(Limits.requestBodyMaxBytes / 4)
        let exactSourceBytes = groups * 3
        #expect(AttachmentProcessor.base64EncodedLength(for: exactSourceBytes) == Int64(Limits.requestBodyMaxBytes))
        #expect(AttachmentProcessor.isWithinEncodedRequestLimit(base64SourceByteCounts: [exactSourceBytes]))
        #expect(!AttachmentProcessor.isWithinEncodedRequestLimit(base64SourceByteCounts: [exactSourceBytes + 1]))
        #expect(AttachmentProcessor.base64EncodedLength(for: -1) == nil)
        #expect(AttachmentProcessor.base64EncodedLength(for: Int64.max) == nil)
        #expect(!AttachmentProcessor.isWithinEncodedRequestLimit(base64SourceByteCounts: [1], otherEncodedBytes: Int64.max))
    }

    /// Creates an isolated temporary directory for synthetic local-file fixtures.
    private static func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ForgetfulChat-attachments-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Creates a solid-color CGImage used only to encode tiny synthetic fixtures.
    private static func bitmap(width: Int, height: Int, red: CGFloat, green: CGFloat, blue: CGFloat) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.setFillColor(red: red, green: green, blue: blue, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// Encodes one CGImage with ImageIO and optional synthetic metadata.
    private static func encode(_ image: CGImage, type: String, properties: [CFString: Any]? = nil) throws -> Data {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, type as CFString, 1, nil) else {
            throw FixtureError.encoderUnavailable
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary?)
        guard CGImageDestinationFinalize(destination) else { throw FixtureError.encodingFailed }
        return output as Data
    }

    /// Encodes two distinct GIF frames to verify that the processor retains only frame zero.
    private static func animatedGIF(_ frames: [CGImage]) throws -> Data {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "com.compuserve.gif" as CFString, frames.count, nil) else {
            throw FixtureError.encoderUnavailable
        }
        for frame in frames { CGImageDestinationAddImage(destination, frame, nil) }
        guard CGImageDestinationFinalize(destination) else { throw FixtureError.encodingFailed }
        return output as Data
    }

    /// Creates a valid HEIC fixture when the current ImageIO build has an HEIC encoder.
    private static func heic(from image: CGImage) -> Data? {
        let supportedTypes = (CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? []
        guard supportedTypes.contains("public.heic") else { return nil }
        return try? encode(image, type: "public.heic")
    }

    /// Provides a tiny valid WebP fixture accepted by the project ImageIO decoder tests.
    private static func tinyWebP() -> Data? {
        Data(base64Encoded: "UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEAAUAmJaQAA3AA/v89WAAAAA==")
    }

    /// Encodes a structurally complete grayscale PNG with declared dimensions above the source pixel cap.
    private static func grayscalePNG(width: Int, height: Int) throws -> Data {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ), let image = context.makeImage() else { throw FixtureError.encoderUnavailable }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "public.png" as CFString, 1, nil) else {
            throw FixtureError.encoderUnavailable
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw FixtureError.encodingFailed }
        return output as Data
    }

    /// Creates a sparse synthetic file of an exact metadata size without writing its payload.
    private static func createSparseFile(at url: URL, size: Int64) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: Data()) else {
            throw FixtureError.fileCreationFailed
        }
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(size))
        try handle.close()
    }

    /// Maps ImageIO type identifiers to the output MIME values used by the processor.
    private static func mimeForOutputType(_ type: String) -> String? {
        let normalized = type.lowercased()
        if normalized.contains("png") { return "image/png" }
        if normalized.contains("jpeg") { return "image/jpeg" }
        if normalized.contains("webp") { return "image/webp" }
        return nil
    }

    /// Fixture-construction failures that do not depend on external files or services.
    private enum FixtureError: Error {
        case encoderUnavailable
        case encodingFailed
        case fileCreationFailed
    }
}

/// Stops after admission so the test inspects the actual request without networking.
@MainActor private final class PhotoAdmissionEngine: OperationEngine {
    /// Leaves the admitted photo request pending.
    func start(handle: OperationHandle, observer: any OperationObserver) {}
    /// No transport resources are held.
    func cancel(chatID: UUID) {}
}
