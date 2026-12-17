// AttachmentProcessor.swift — bounded, store-independent ingestion of local attachments.
// It owns no persistent state: each call returns transformed RAM payloads and
// sanitized per-file rejections for a later store to admit or discard.
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import PDFKit

/// Result of one attachment-processing batch; `attachments` contains only newly
/// accepted items, while existing items supplied as budget context remain owned
/// by the caller. Cancellation never returns a partially transformed item.
public struct AttachmentProcessingResult: Sendable {
    /// Newly accepted items committed by the store when still eligible.
    public let attachments: [Attachment]
    /// Sanitized per-file rejections from this processing batch.
    public let rejections: [AttachmentRejection]
    /// Whether processing stopped cooperatively before all URLs were handled.
    public let wasCancelled: Bool
}

/// Converts supported local files into bounded in-memory attachment payloads.
/// Each file is admitted sequentially against existing and earlier accepted
/// source-byte/count budgets; it retains no URL, bookmark, or disk staging data.
struct AttachmentProcessor {
    /// Async test seam called after each bounded read chunk to coordinate mutation
    /// and cancellation tests without changing production processing behavior.
    typealias ReadChunkObserver = @Sendable (Int) async -> Void

    private let afterReadChunk: ReadChunkObserver?
    private let readChunkBytes = 64 * 1024

    /// Creates a processor with an optional observer for deterministic read-race tests.
    init(afterReadChunk: ReadChunkObserver? = nil) {
        self.afterReadChunk = afterReadChunk
    }

    /// Processes URLs in order and returns completed attachments plus per-file
    /// failures. Existing attachments constrain count and source-byte admission,
    /// but are never copied into this batch's result.
    func process(_ urls: [URL], existingAttachments: [Attachment] = []) async -> AttachmentProcessingResult {
        var accepted: [Attachment] = []
        var rejections: [AttachmentRejection] = []
        var totalSourceBytes: Int64 = 0
        var existingBudgetIsValid = existingAttachments.count <= Limits.maxAttachments

        for attachment in existingAttachments {
            guard attachment.reservedBytes >= 0 else {
                existingBudgetIsValid = false
                break
            }
            let (nextTotal, overflow) = totalSourceBytes.addingReportingOverflow(attachment.reservedBytes)
            if overflow {
                existingBudgetIsValid = false
                break
            }
            totalSourceBytes = nextTotal
        }
        if totalSourceBytes > Int64(Limits.totalAttachmentBytes) {
            existingBudgetIsValid = false
        }

        for url in urls {
            if Task.isCancelled {
                return AttachmentProcessingResult(attachments: accepted, rejections: rejections, wasCancelled: true)
            }

            let fileName = Self.sanitizedFileName(for: url)
            guard existingBudgetIsValid else {
                rejections.append(AttachmentRejection(fileName: fileName, reason: "The existing attachment budget is unavailable."))
                continue
            }
            guard existingAttachments.count + accepted.count < Limits.maxAttachments else {
                rejections.append(AttachmentRejection(fileName: fileName, reason: "The attachment count limit is reached."))
                continue
            }

            do {
                let transformed = try await processOne(url, fileName: fileName, usedSourceBytes: totalSourceBytes)
                try Task.checkCancellation()
                accepted.append(transformed)
                let (nextTotal, overflow) = totalSourceBytes.addingReportingOverflow(transformed.reservedBytes)
                guard !overflow else {
                    // Admission checked this same addition before reading; this is an invariant guard.
                    accepted.removeLast()
                    rejections.append(AttachmentRejection(fileName: fileName, reason: "The aggregate attachment limit is reached."))
                    continue
                }
                totalSourceBytes = nextTotal
            } catch is CancellationError {
                return AttachmentProcessingResult(attachments: accepted, rejections: rejections, wasCancelled: true)
            } catch let failure as ProcessingFailure {
                rejections.append(AttachmentRejection(fileName: fileName, reason: failure.reason))
            } catch {
                rejections.append(AttachmentRejection(fileName: fileName, reason: ProcessingFailure.readFailed.reason))
            }
        }

        if Task.isCancelled {
            return AttachmentProcessingResult(attachments: accepted, rejections: rejections, wasCancelled: true)
        }
        return AttachmentProcessingResult(attachments: accepted, rejections: rejections, wasCancelled: false)
    }

    /// Rechecks encoded request capacity after base64 expansion. The caller adds
    /// already-serialized non-base64 bytes; invalid or overflowing sizes fail closed.
    static func isWithinEncodedRequestLimit(
        base64SourceByteCounts: [Int64],
        otherEncodedBytes: Int64 = 0
    ) -> Bool {
        guard otherEncodedBytes >= 0 else { return false }
        var total = otherEncodedBytes
        for sourceBytes in base64SourceByteCounts {
            guard let encodedBytes = base64EncodedLength(for: sourceBytes) else { return false }
            let (nextTotal, overflow) = total.addingReportingOverflow(encodedBytes)
            guard !overflow else { return false }
            total = nextTotal
        }
        return total <= Int64(Limits.requestBodyMaxBytes)
    }

    /// Returns the padded base64 byte length for a nonnegative source length,
    /// or nil when the length is invalid or arithmetic would overflow.
    static func base64EncodedLength(for sourceBytes: Int64) -> Int64? {
        guard sourceBytes >= 0 else { return nil }
        let groups = sourceBytes / 3 + (sourceBytes % 3 == 0 ? 0 : 1)
        let (encodedBytes, overflow) = groups.multipliedReportingOverflow(by: 4)
        return overflow ? nil : encodedBytes
    }

    /// Opens and transforms one file, releasing its security-scoped grant and
    /// descriptor exactly once on success, rejection, or cancellation.
    private func processOne(_ url: URL, fileName: String, usedSourceBytes: Int64) async throws -> Attachment {
        guard url.isFileURL, !url.path.contains("\0") else { throw ProcessingFailure.notLocal }

        let didStartAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccess { url.stopAccessingSecurityScopedResource() }
        }

        var linkMetadata = stat()
        let linkResult = url.path.withCString { Darwin.lstat($0, &linkMetadata) }
        guard linkResult == 0 else { throw ProcessingFailure.readFailed }
        guard Self.isRegularFile(linkMetadata) else { throw ProcessingFailure.notRegular }

        let fileDescriptor = url.path.withCString {
            Darwin.open($0, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        }
        guard fileDescriptor >= 0 else { throw ProcessingFailure.readFailed }
        defer { _ = Darwin.close(fileDescriptor) }

        var initialMetadata = stat()
        guard Darwin.fstat(fileDescriptor, &initialMetadata) == 0,
              Self.isRegularFile(initialMetadata),
              initialMetadata.st_dev == linkMetadata.st_dev,
              initialMetadata.st_ino == linkMetadata.st_ino,
              initialMetadata.st_size >= 0 else {
            throw ProcessingFailure.notRegular
        }

        let sourceBytes = Int64(initialMetadata.st_size)
        let (aggregateBytes, overflow) = usedSourceBytes.addingReportingOverflow(sourceBytes)
        guard !overflow, aggregateBytes <= Int64(Limits.totalAttachmentBytes) else {
            throw ProcessingFailure.aggregateLimit
        }

        let suffix = Self.suffix(for: url)
        guard FileSuffixes.allowed.contains(suffix) || Self.heicSuffixes.contains(suffix) else {
            throw ProcessingFailure.unsupportedType
        }

        if Self.imageSuffixes.contains(suffix) {
            guard sourceBytes <= Int64(Limits.rawImageMaxBytes) else { throw ProcessingFailure.imageSourceLimit }
            let input = try await read(fileDescriptor, targetByteCount: Int(sourceBytes))
            try Self.requireUnchanged(fileDescriptor, initial: initialMetadata)
            try Task.checkCancellation()
            let (bytes, mime, original, processed) = try Self.transformImage(input)
            return Attachment(id: UUID(), kind: .image(fileName: fileName, bytes: bytes, mime: mime), reservedBytes: sourceBytes,
                              originalPixels: original, deliveredPixels: processed)
        }

        if suffix == ".pdf" {
            guard sourceBytes <= 20 * 1024 * 1024 else { throw ProcessingFailure.pdfLimit }
            let input = try await read(fileDescriptor, targetByteCount: Int(sourceBytes))
            try Self.requireUnchanged(fileDescriptor, initial: initialMetadata)
            let (text, truncated) = try Self.extractPDFText(input)
            return Attachment(id: UUID(), kind: .text(fileName: fileName, text: text, truncated: truncated), reservedBytes: sourceBytes)
        }

        if Self.textSuffixes.contains(suffix) {
            let cap = Int64(Limits.textAttachmentReadBytes)
            let readCount = Int(min(sourceBytes, cap))
            let input = try await read(fileDescriptor, targetByteCount: readCount)
            try Self.requireUnchanged(fileDescriptor, initial: initialMetadata)
            try Task.checkCancellation()
            let (text, truncated) = try Self.decodeText(input, sourceBytes: sourceBytes)
            return Attachment(id: UUID(), kind: .text(fileName: fileName, text: text, truncated: truncated), reservedBytes: sourceBytes)
        }

        if sourceBytes > Int64(Limits.binaryInlineMaxBytes) {
            // Large binary attachments intentionally use only stable file metadata.
            try Self.requireUnchanged(fileDescriptor, initial: initialMetadata)
            try Task.checkCancellation()
            return Attachment(id: UUID(), kind: .note(fileName: fileName, sizeBytes: sourceBytes), reservedBytes: sourceBytes)
        }

        let input = try await read(fileDescriptor, targetByteCount: Int(sourceBytes))
        try Self.requireUnchanged(fileDescriptor, initial: initialMetadata)
        try Task.checkCancellation()
        return Attachment(id: UUID(), kind: .binary(fileName: fileName, base64: input.base64EncodedString()), reservedBytes: sourceBytes)
    }

    /// Extracts selectable PDF text locally for generic chat endpoints; no file upload or persistent provider file ID is created.
    /// LLM APIs usually accept text as message text and images as base64 image parts. Native PDF parts vary by provider;
    /// this compatible path sends extracted text, not PDF base64 that a text-only model cannot interpret. Scans require OCR.
    private static func extractPDFText(_ data: Data) throws -> (String, Bool) {
        guard let document = PDFDocument(data: data), !document.isLocked else { throw ProcessingFailure.invalidPDF }
        guard document.pageCount <= 100 else { throw ProcessingFailure.pdfLimit }
        var output = Data()
        var truncated = false
        var hasText = false
        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { throw ProcessingFailure.invalidPDF }
            let pageText = page.string ?? ""
            hasText = hasText || !pageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let text = "\n[Page \(index + 1)]\n" + pageText
            let bytes = Data(text.utf8)
            let remaining = Limits.textAttachmentReadBytes - output.count
            output.append(bytes.prefix(remaining))
            if bytes.count > remaining || output.count == Limits.textAttachmentReadBytes {
                truncated = bytes.count > remaining || index + 1 < document.pageCount
                break
            }
        }
        // Avoid cutting a multibyte UTF-8 character at the bounded output edge.
        while String(data: output, encoding: .utf8) == nil, !output.isEmpty { output.removeLast() }
        let text = String(data: output, encoding: .utf8) ?? ""
        guard hasText else {
            throw ProcessingFailure.pdfNeedsOCR
        }
        return (text, truncated)
    }

    /// Reads no more than the caller's staged byte cap, checking cancellation
    /// between 64 KiB chunks so a canceled operation cannot publish partial data.
    private func read(_ fileDescriptor: Int32, targetByteCount: Int) async throws -> Data {
        var result = Data()
        result.reserveCapacity(targetByteCount)
        var buffer = [UInt8](repeating: 0, count: readChunkBytes)

        while result.count < targetByteCount {
            try Task.checkCancellation()
            let requested = min(buffer.count, targetByteCount - result.count)
            let bytesRead = buffer.withUnsafeMutableBytes { storage in
                Darwin.read(fileDescriptor, storage.baseAddress, requested)
            }
            if bytesRead < 0 {
                if errno == EINTR { continue }
                throw ProcessingFailure.readFailed
            }
            if bytesRead == 0 { break }
            result.append(contentsOf: buffer.prefix(bytesRead))
            await afterReadChunk?(result.count)
        }

        try Task.checkCancellation()
        guard result.count == targetByteCount else { throw ProcessingFailure.changed }
        return result
    }

    /// Decodes one supported image after source metadata bounds, downsamples it,
    /// and re-encodes without source metadata using the actual output MIME type.
    private static func transformImage(_ input: Data) throws -> (Data, String, PhotoDimensions, PhotoDimensions) {
        guard let source = CGImageSourceCreateWithData(input as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let widthValue = properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let heightValue = properties[kCGImagePropertyPixelHeight] as? NSNumber,
              let width = Int(exactly: widthValue.int64Value),
              let height = Int(exactly: heightValue.int64Value),
              width > 0, height > 0 else {
            throw ProcessingFailure.invalidImage
        }

        let (sourcePixels, overflow) = width.multipliedReportingOverflow(by: height)
        guard !overflow, sourcePixels <= Limits.transformedImageMaxPixels else {
            throw ProcessingFailure.imagePixelLimit
        }
        guard let sourceType = CGImageSourceGetType(source) as String? else {
            throw ProcessingFailure.invalidImage
        }

        let preferredOutputType = try Self.outputType(for: sourceType)
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: NSNumber(value: Limits.transformedImageMaxPixelSide),
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            throw ProcessingFailure.invalidImage
        }

        let availableTypes = (CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? []
        let outputType = availableTypes.contains(preferredOutputType) ? preferredOutputType : "public.png"
        guard availableTypes.contains(outputType) else { throw ProcessingFailure.imageEncodeFailed }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, outputType as CFString, 1, nil) else {
            throw ProcessingFailure.imageEncodeFailed
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw ProcessingFailure.imageEncodeFailed }

        let encoded = output as Data
        guard let encodedSource = CGImageSourceCreateWithData(encoded as CFData, nil),
              let actualType = CGImageSourceGetType(encodedSource) as String?,
              let mime = Self.mimeType(for: actualType) else {
            throw ProcessingFailure.imageEncodeFailed
        }
        // EXIF orientations 5–8 exchange axes when ImageIO applies the display transform.
        let rotated = (5...8).contains(properties[kCGImagePropertyOrientation] as? Int ?? 1)
        let original = PhotoDimensions(width: rotated ? height : width, height: rotated ? width : height)
        return (encoded, mime, original, PhotoDimensions(width: image.width, height: image.height))
    }

    /// Selects a metadata-free output format supported by the source image family.
    private static func outputType(for sourceType: String) throws -> String {
        let normalized = sourceType.lowercased()
        if normalized.contains("png") { return "public.png" }
        if normalized.contains("jpeg") || normalized == "public.jpg" { return "public.jpeg" }
        if normalized.contains("webp") { return "org.webmproject.webp" }
        if normalized.contains("gif") || normalized.contains("heic") || normalized.contains("heif") {
            return "public.png"
        }
        throw ProcessingFailure.invalidImage
    }

    /// Maps an ImageIO output type identifier to its wire MIME, rejecting unknown output types.
    private static func mimeType(for imageType: String) -> String? {
        let normalized = imageType.lowercased()
        if normalized.contains("png") { return "image/png" }
        if normalized.contains("jpeg") || normalized == "public.jpg" { return "image/jpeg" }
        if normalized.contains("webp") { return "image/webp" }
        return nil
    }

    /// Decodes strict UTF-8, strips an optional BOM, and removes only an incomplete
    /// trailing scalar when the bounded read ends inside a valid multibyte character.
    private static func decodeText(_ input: Data, sourceBytes: Int64) throws -> (String, Bool) {
        var bytes = [UInt8](input)
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes.removeFirst(3) }
        let truncated = sourceBytes > Int64(Limits.textAttachmentReadBytes)
        let validCount = try Self.completeUTF8PrefixLength(bytes, allowIncompleteTail: truncated)
        let textBytes = Data(bytes.prefix(validCount))
        guard let text = String(data: textBytes, encoding: .utf8) else { throw ProcessingFailure.invalidText }
        return (text, truncated)
    }

    /// Validates each UTF-8 scalar and returns the complete prefix length; malformed
    /// interior bytes always fail, while a valid but incomplete final scalar is dropped.
    private static func completeUTF8PrefixLength(_ bytes: [UInt8], allowIncompleteTail: Bool) throws -> Int {
        var index = 0
        while index < bytes.count {
            let first = bytes[index]
            let length: Int
            switch first {
            case 0x00...0x7F: length = 1
            case 0xC2...0xDF: length = 2
            case 0xE0...0xEF: length = 3
            case 0xF0...0xF4: length = 4
            default: throw ProcessingFailure.invalidText
            }
            if index + length > bytes.count {
                if allowIncompleteTail { return index }
                throw ProcessingFailure.invalidText
            }
            if length > 1 {
                let second = bytes[index + 1]
                guard (0x80...0xBF).contains(second) else { throw ProcessingFailure.invalidText }
                if first == 0xE0 && second < 0xA0 { throw ProcessingFailure.invalidText }
                if first == 0xED && second > 0x9F { throw ProcessingFailure.invalidText }
                if first == 0xF0 && second < 0x90 { throw ProcessingFailure.invalidText }
                if first == 0xF4 && second > 0x8F { throw ProcessingFailure.invalidText }
                if length > 2 {
                    for continuationIndex in (index + 2)..<(index + length) {
                        guard (0x80...0xBF).contains(bytes[continuationIndex]) else {
                            throw ProcessingFailure.invalidText
                        }
                    }
                }
            }
            index += length
        }
        return index
    }

    /// Rejects a file whose identity, size, or modification timestamps changed during processing.
    private static func requireUnchanged(_ fileDescriptor: Int32, initial: stat) throws {
        var current = stat()
        guard Darwin.fstat(fileDescriptor, &current) == 0,
              current.st_dev == initial.st_dev,
              current.st_ino == initial.st_ino,
              current.st_size == initial.st_size,
              current.st_mtimespec.tv_sec == initial.st_mtimespec.tv_sec,
              current.st_mtimespec.tv_nsec == initial.st_mtimespec.tv_nsec,
              current.st_ctimespec.tv_sec == initial.st_ctimespec.tv_sec,
              current.st_ctimespec.tv_nsec == initial.st_ctimespec.tv_nsec else {
            throw ProcessingFailure.changed
        }
    }

    /// Tests the POSIX file-type bits without following a symbolic link.
    private static func isRegularFile(_ metadata: stat) -> Bool {
        metadata.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG)
    }

    /// Returns a lowercased dotted extension for the selected URL.
    private static func suffix(for url: URL) -> String {
        let extensionName = url.pathExtension.lowercased()
        return extensionName.isEmpty ? "" : ".\(extensionName)"
    }

    /// Keeps only a bounded, control-free basename for display and rejection records.
    private static func sanitizedFileName(for url: URL) -> String {
        let cleanScalars = url.lastPathComponent.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) && $0 != "/" && $0 != "\\"
        }
        let name = String(String.UnicodeScalarView(cleanScalars).prefix(Limits.maxCardFileNameChars))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty || name == "." || name == ".." ? "attachment" : name
    }

    /// Known textual attachment suffixes whose malformed UTF-8 must be rejected,
    /// rather than treated as best-effort binary: txt, md, json, csv, tsv, svg,
    /// html, css, js, py, and swift.
    private static let textSuffixes: Set<String> = [
        ".txt", ".md", ".json", ".csv", ".tsv", ".svg", ".html", ".css", ".js", ".py", ".swift"
    ]

    /// Image inputs that receive source-image caps and ImageIO transformation.
    private static let imageSuffixes: Set<String> = [
        ".png", ".jpg", ".jpeg", ".webp", ".gif", ".heic", ".heif"
    ]

    /// HEIC-family suffixes admitted by SPEC §3.5 although they are absent from the generic file URL allowlist.
    private static let heicSuffixes: Set<String> = [".heic", ".heif"]
}

/// Fixed, user-safe failure categories that never include a source path or contents.
private enum ProcessingFailure: Error {
    case invalidPDF
    case pdfLimit
    case pdfNeedsOCR
    case notLocal
    case notRegular
    case readFailed
    case unsupportedType
    case imageSourceLimit
    case imagePixelLimit
    case imageEncodeFailed
    case invalidImage
    case invalidText
    case changed
    case aggregateLimit

    /// Returns a stable sanitized message suitable for an attachment rejection.
    var reason: String {
        switch self {
        case .invalidPDF: "The PDF is invalid or password-protected."
        case .pdfLimit: "PDF attachments support up to 20 MiB and 100 pages."
        case .pdfNeedsOCR: "The PDF has no selectable text. OCR is required; attach page images to a vision model instead."
        case .notLocal: "Only local files can be attached."
        case .notRegular: "This item is not a regular file."
        case .readFailed: "The file could not be read."
        case .unsupportedType: "This file type is not supported."
        case .imageSourceLimit: "The image source exceeds 20 MiB."
        case .imagePixelLimit: "The image dimensions exceed the supported limit."
        case .imageEncodeFailed: "The image could not be transformed."
        case .invalidImage: "The image could not be decoded."
        case .invalidText: "The text file is not valid UTF-8."
        case .changed: "The file changed while it was being read."
        case .aggregateLimit: "The aggregate attachment limit is reached."
        }
    }
}
