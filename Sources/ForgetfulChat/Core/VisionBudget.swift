// VisionBudget.swift — RAM-only wire resizing and shared visual context estimates.
import Foundation
import ImageIO

/// Separates encoded transport size from estimated vision encoder work.
enum VisionBudget {
    /// Reads the actual final multipart images after adaptive resizing, preserving upload order.
    static func recordDelivery(_ snapshot: RequestSnapshot, on message: inout Message) {
        let indices = message.attachments.indices.filter { message.attachments[$0].isReferenceImage }
        guard !indices.isEmpty, case .array(let messages)? = snapshot.body["messages"],
              let user = messages.last(where: { value in
                  if case .object(let fields) = value { return fields["role"] == .string("user") }
                  return false
              }) else { return }
        var position = 0
        _ = transform(user) { bytes in
            defer { position += 1 }
            guard position < indices.count,
                  let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                  let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = info[kCGImagePropertyPixelWidth] as? Int,
                  let height = info[kCGImagePropertyPixelHeight] as? Int else { return nil }
            message.attachments[indices[position]].deliveredPixels = PhotoDimensions(width: width, height: height)
            return nil
        }
    }

    /// Counts text and framing as UTF-8 bytes and vision inputs as padded 16-pixel patches.
    static func cost(_ message: JSONValue) throws -> Int {
        var visual = 0
        let stripped = transform(message) { bytes in
            guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                  let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let w = info[kCGImagePropertyPixelWidth] as? Int,
                  let h = info[kCGImagePropertyPixelHeight] as? Int,
                  (1...2048).contains(w), (1...2048).contains(h) else { return nil }
            visual += 64 + ((w + 15) / 16) * ((h + 15) / 16)
            return ""
        }
        return try JsonHelpers.data(from: stripped).count + 32 + visual
    }

    /// Downsamples oversized inputs from the original upload on each attempt to avoid cumulative JPEG loss.
    static func compact(_ bytes: Data, mime: String, side: Int) throws -> (Data, String) {
        try autoreleasepool {
            guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                  let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let w = info[kCGImagePropertyPixelWidth] as? Int,
                  let h = info[kCGImagePropertyPixelHeight] as? Int,
                  max(w,h) > side || bytes.count > 2 * 1024 * 1024 else { return (bytes, mime) }
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceCreateThumbnailWithTransform: true]
            let data = NSMutableData()
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
                  let dest = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil)
            else { throw RequestBuildError.invalidSettings }
            CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.84] as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { throw RequestBuildError.invalidSettings }
            return (data as Data, "image/jpeg")
        }
    }

    /// Visits only app-built multipart image URLs. Never interprets text as attachment data.
    private static func transform(_ message: JSONValue, replace: (Data) throws -> String?) rethrows -> JSONValue {
        guard case .object(var fields) = message, case .array(let parts)? = fields["content"] else { return message }
        fields["content"] = .array(try parts.map { part in
            guard case .object(var item) = part, case .object(let image)? = item["image_url"],
                  case .string(let url)? = image["url"], let comma = url.firstIndex(of: ","),
                  let bytes = Data(base64Encoded: String(url[url.index(after: comma)...])),
                  let replacement = try replace(bytes) else { return part }
            item["image_url"] = .object(["url": .string(replacement)])
            return .object(item)
        })
        return .object(fields)
    }
}
