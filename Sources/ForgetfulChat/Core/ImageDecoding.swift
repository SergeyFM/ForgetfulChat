// ImageDecoding.swift — validates and materializes provider-generated images
// in bounded RAM for MessagePart.image; it never creates temporary files.
import AppKit
import CoreFoundation
import ImageIO

/// Sanitized errors emitted when an image payload cannot become a bounded visible part.
enum ImageDecodeError: LocalizedError, Equatable {
    case notAnImage
    case oversized
    case decodeFailed

    /// Short user-safe text that never includes bytes, paths or provider content.
    var errorDescription: String? {
        switch self {
        case .notAnImage: "The generated file is not a supported image."
        case .oversized: "The returned image exceeds the image pixel limit or available session memory. Request a smaller image, remove retained content, or raise the session memory limit in Settings."
        case .decodeFailed: "The generated image could not be decoded."
        }
    }
}

/// Decoded save payload and its actual output media type and pixel dimensions.
struct DecodedImage: Sendable, Equatable {
    let data: Data
    let mimeType: String
    let fileExtension: String
    let pixelWidth: Int
    let pixelHeight: Int
}

/// ImageIO/AppKit decoder for the in-memory generated-image result.
enum ImageDecoding {
    /// Magic-identified provider formats; GIF and HEIF require metadata-stripping PNG conversion.
    private enum SourceFormat: Equatable {
        case png
        case jpeg
        case webp
        case gif
        case heif

        /// Whether the source must be re-encoded into a saveable PNG payload.
        var needsPNGEncoding: Bool { self == .gif || self == .heif }

        /// MIME and extension for the bytes returned to presentation and explicit save.
        var outputType: (mime: String, fileExtension: String) {
            switch self {
            case .png: ("image/png", "png")
            case .jpeg: ("image/jpeg", "jpeg")
            case .webp: ("image/webp", "webp")
            case .gif, .heif: ("image/png", "png")
            }
        }
    }

    /// Validates magic and decoded dimensions, preserving supported static bytes or converting GIF/HEIF to PNG.
    static func decode(_ bytes: Data, maxPixels: Int = Limits.generatedImageMaxPixels) throws -> DecodedImage {
        let (source, format, width, height) = try metadata(for: bytes)

        let pixelLimit = min(maxPixels, Limits.generatedImageMaxPixels)
        guard pixelLimit > 0, pixelCount(width: width, height: height) <= pixelLimit else {
            throw ImageDecodeError.oversized
        }
        guard CGImageSourceGetStatus(source) == .statusComplete,
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary),
              validDimensions(width: image.width, height: image.height) else {
            throw ImageDecodeError.decodeFailed
        }
        guard pixelCount(width: image.width, height: image.height) <= pixelLimit else {
            throw ImageDecodeError.oversized
        }

        let output: Data
        if format.needsPNGEncoding {
            // Re-encoding only animated/HEIF sources makes the first GIF frame and
            // HEIF conversion explicit while dropping source metadata in RAM.
            guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]),
                  png.count <= Limits.perAssetMaxBytes else {
                throw ImageDecodeError.decodeFailed
            }
            output = png
        } else {
            // PNG/JPEG/WebP retain exact provider bytes so Save uses the real format and extension.
            output = bytes
        }
        let type = format.outputType
        return DecodedImage(
            data: output,
            mimeType: type.mime,
            fileExtension: type.fileExtension,
            pixelWidth: image.width,
            pixelHeight: image.height
        )
    }

    /// Reads source dimensions without materializing pixels, enforcing the same global cap as decoding.
    static func decodedPixelCount(_ bytes: Data) throws -> Int {
        let (_, _, width, height) = try metadata(for: bytes)
        let count = pixelCount(width: width, height: height)
        guard count <= Limits.generatedImageMaxPixels else { throw ImageDecodeError.oversized }
        return count
    }

    /// Validates bounded source bytes and reads uncached metadata before any pixel allocation.
    private static func metadata(for bytes: Data) throws -> (CGImageSource, SourceFormat, Int, Int) {
        guard bytes.count <= Limits.perAssetMaxBytes else { throw ImageDecodeError.decodeFailed }
        guard let format = sourceFormat(for: bytes) else { throw ImageDecodeError.notAnImage }
        guard let source = CGImageSourceCreateWithData(bytes as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let widthValue = properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let heightValue = properties[kCGImagePropertyPixelHeight] as? NSNumber,
              let width = Int(exactly: widthValue.int64Value),
              let height = Int(exactly: heightValue.int64Value),
              validDimensions(width: width, height: height) else {
            throw ImageDecodeError.decodeFailed
        }

        return (source, format, width, height)
    }

    /// Identifies only the formats allowed by SPEC §3.4/§3.5 without trusting a response MIME header.
    private static func sourceFormat(for bytes: Data) -> SourceFormat? {
        let prefix = Array(bytes.prefix(12))
        if prefix.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return .png }
        if prefix.starts(with: [0xFF, 0xD8, 0xFF]) { return .jpeg }
        if prefix.count >= 12,
           prefix[0..<4].elementsEqual(Array("RIFF".utf8)),
           prefix[8..<12].elementsEqual(Array("WEBP".utf8)) { return .webp }
        if prefix.starts(with: Array("GIF8".utf8)) { return .gif }
        if prefix.count >= 12,
           prefix[4..<8].elementsEqual(Array("ftyp".utf8)),
           let brand = String(bytes: prefix[8..<12], encoding: .ascii),
           ["heic", "heix", "mif1", "mif2", "mshp"].contains(brand) { return .heif }
        return nil
    }

    /// Rejects nonpositive dimensions before the caller checks their bounded pixel product.
    private static func validDimensions(width: Int, height: Int) -> Bool {
        width > 0 && height > 0
    }

    /// Reports an overflow-safe source-pixel product, saturating above the decode cap on overflow.
    private static func pixelCount(width: Int, height: Int) -> Int {
        let (count, overflow) = width.multipliedReportingOverflow(by: height)
        return overflow ? Int.max : count
    }
}
