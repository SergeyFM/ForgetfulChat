// ImageDecodingTests.swift — synthetic image fixtures for bounded in-memory decoding.
import AppKit
import CoreFoundation
import CoreGraphics
import ImageIO
import Testing
@testable import ForgetfulChat

/// Verifies byte preservation, safe conversions, type sniffing and decoded-pixel bounds.
@MainActor
struct ImageDecodingTests {
    /// PNG, JPEG and WebP outputs preserve their exact source bytes and actual format metadata.
    @Test func preservesPNGJPEGAndWebPBytes() throws {
        let bitmap = try #require(Self.bitmap(color: NSColor(red: 1, green: 0, blue: 0, alpha: 1)))
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        let jpeg = try #require(bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.8]))
        let webp = try Self.tinyWebP()

        let decodedPNG = try ImageDecoding.decode(png)
        #expect(decodedPNG.data == png)
        #expect(decodedPNG.mimeType == "image/png")
        #expect(decodedPNG.fileExtension == "png")
        let decodedJPEG = try ImageDecoding.decode(jpeg)
        #expect(decodedJPEG.data == jpeg)
        #expect(decodedJPEG.mimeType == "image/jpeg")
        #expect(decodedJPEG.fileExtension == "jpeg")
        let decodedWebP = try ImageDecoding.decode(webp)
        #expect(decodedWebP.data == webp)
        #expect(decodedWebP.mimeType == "image/webp")
        #expect(decodedWebP.fileExtension == "webp")
    }

    /// Animated GIF conversion returns only its first frame as a metadata-free PNG payload.
    @Test func convertsFirstGIFFrameToPNG() throws {
        let first = try #require(Self.bitmap(color: NSColor(red: 1, green: 0, blue: 0, alpha: 1)))
        let second = try #require(Self.bitmap(color: NSColor(red: 0, green: 0, blue: 1, alpha: 1)))
        let gif = try Self.animatedGIF(frames: [first.cgImage!, second.cgImage!])

        let decoded = try ImageDecoding.decode(gif)
        let source = try #require(CGImageSourceCreateWithData(gif as CFData, nil))
        let firstFrame = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let expected = try #require(NSBitmapImageRep(cgImage: firstFrame).representation(using: .png, properties: [:]))
        #expect(decoded.data == expected)
        #expect(decoded.mimeType == "image/png")
        #expect(decoded.fileExtension == "png")
        #expect(decoded.pixelWidth == first.pixelsWide)
        #expect(decoded.pixelHeight == first.pixelsHigh)
    }

    /// HEIC input converts in RAM to PNG with the decoded source dimensions.
    @Test func convertsHEICToPNG() throws {
        let bitmap = try #require(Self.bitmap(color: NSColor(red: 0, green: 1, blue: 0, alpha: 1)))
        let heic = try Self.heic(from: bitmap.cgImage!)

        let decoded = try ImageDecoding.decode(heic)
        #expect(decoded.mimeType == "image/png")
        #expect(decoded.fileExtension == "png")
        #expect(decoded.data.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        #expect(decoded.pixelWidth == 2)
        #expect(decoded.pixelHeight == 2)
    }

    /// Unsupported magic and invalid image payloads produce distinct sanitized failures.
    @Test func rejectsUnsupportedAndInvalidImageData() throws {
        do {
            _ = try ImageDecoding.decode(Data("private fixture".utf8))
            Issue.record("Unsupported bytes unexpectedly decoded.")
        } catch let error as ImageDecodeError {
            #expect(error == .notAnImage)
            #expect(error.localizedDescription == "The generated file is not a supported image.")
        }

        do {
            _ = try ImageDecoding.decode(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
            Issue.record("Truncated PNG unexpectedly decoded.")
        } catch let error as ImageDecodeError {
            #expect(error == .decodeFailed)
            #expect(error.localizedDescription == "The generated image could not be decoded.")
        }
    }

    /// The decoder rejects encoded payloads above the shared per-asset transport ceiling.
    @Test func rejectsPayloadAboveAssetLimit() {
        let tooLarge = Data(repeating: 0, count: Limits.perAssetMaxBytes + 1)
        do {
            _ = try ImageDecoding.decode(tooLarge)
            Issue.record("Oversized encoded bytes unexpectedly decoded.")
        } catch let error as ImageDecodeError {
            #expect(error == .decodeFailed)
        } catch {
            Issue.record("Decoder returned a non-sanitized error type.")
        }
    }

    /// Encodes a structurally complete grayscale PNG above the shared decoded-pixel ceiling.
    @Test func rejectsDecodedPixelCountAboveLimit() throws {
        let width = 8_192
        let height = 4_097
        let (pixelCount, overflow) = width.multipliedReportingOverflow(by: height)
        #expect(!overflow)
        #expect(pixelCount == Limits.generatedImageMaxPixels + width)

        let png = try Self.grayscalePNG(width: width, height: height)
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        #expect(CGImageSourceGetStatus(source) == .statusComplete)
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == width)
        #expect(properties[kCGImagePropertyPixelHeight] as? Int == height)

        do {
            _ = try ImageDecoding.decode(png)
            Issue.record("Above-limit dimensions unexpectedly decoded.")
        } catch let error as ImageDecodeError {
            #expect(error == .oversized)
        }
    }

    /// Creates a small deterministic bitmap suitable for encoding as synthetic source fixtures.
    private static func bitmap(color: NSColor) -> NSBitmapImageRep? {
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }
        for y in 0..<2 {
            for x in 0..<2 { bitmap.setColor(color, atX: x, y: y) }
        }
        return bitmap
    }

    /// Builds a two-frame GIF in memory to verify first-frame-only handling.
    private static func animatedGIF(frames: [CGImage]) throws -> Data {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "com.compuserve.gif" as CFString, frames.count, nil) else {
            throw FixtureError.encoderUnavailable
        }
        for frame in frames { CGImageDestinationAddImage(destination, frame, nil) }
        guard CGImageDestinationFinalize(destination) else { throw FixtureError.encodingFailed }
        return output as Data
    }

    /// Encodes a HEIC image with the installed ImageIO encoder for a real conversion-path test.
    private static func heic(from image: CGImage) throws -> Data {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "public.heic" as CFString, 1, nil) else {
            throw FixtureError.encoderUnavailable
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw FixtureError.encodingFailed }
        return output as Data
    }

    /// Supplies a valid minimal one-pixel WebP because this macOS ImageIO build decodes but does not encode WebP.
    private static func tinyWebP() throws -> Data {
        guard let data = Data(base64Encoded: "UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEAAUAmJaQAA3AA/v89WAAAAA==") else {
            throw FixtureError.encodingFailed
        }
        return data
    }

    /// Creates a complete grayscale PNG using ImageIO so its dimensions and compressed pixel data agree.
    private static func grayscalePNG(width: Int, height: Int) throws -> Data {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { throw FixtureError.encoderUnavailable }
        context.setFillColor(gray: 0.5, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context.makeImage() else { throw FixtureError.encodingFailed }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "public.png" as CFString, 1, nil) else {
            throw FixtureError.encoderUnavailable
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw FixtureError.encodingFailed }
        return output as Data
    }

    /// Identifies synthetic fixture setup failures without embedding runtime paths or external data.
    private enum FixtureError: Error {
        case encoderUnavailable
        case encodingFailed
    }
}
