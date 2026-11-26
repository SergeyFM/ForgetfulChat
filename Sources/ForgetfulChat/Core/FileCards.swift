// FileCards.swift — bounded, side-effect-free extraction of user-saveable companion cards.
// It only interprets completed fences and allowlisted links; remote URLs remain untouched until an explicit Save.
import Foundation

/// Sanitized failure when an answer changes or no longer matches a parsed inline card.
public enum FileCardDecodeError: Error, Sendable {
    /// The source range, encoding, or expected byte count does not match the selected card.
    case invalidSource
}

/// Parses answer text into stable inline-byte and remote-URL cards without mutating the transcript.
public enum FileCardParser {
    private static let maximumCards = 100
    private static let maximumLines = 16_384
    private static let maximumInlineCodeRanges = 10_000
    private static let maximumURLBytes = 8_192
    private static let maximumFenceInfoBytes = 512

    /// Canonical inline decode ceiling shared with the explicit Save implementation.
    public static var maximumDecodedBytes: Int { Limits.base64DecodeMaxBytes }
    /// Maximum retained answer size shared with parser and explicit-save peak accounting.
    public static var maximumSourceBytes: Int { Limits.answerTextMaxBytes }
    /// Canonical per-URL fetch ceiling enforced by RequestCoordinator.
    public static var maximumRemoteDownloadBytes: Int { Limits.fileCardDownloadMaxBytes }
    /// Canonical basename character ceiling used by parser and Save panel.
    public static var maximumFileNameCharacters: Int { Limits.maxCardFileNameChars }

    /// Extracts completed file/base64 fences, base64 data URIs, and allowlisted HTTP(S) file links.
    /// IDs use UTF-8 source offsets and type, so reparsing a growing answer does not duplicate completed cards.
    public static func parse(_ source: String) -> [FileCard] {
        let sourceByteCount = source.utf8.count
        guard sourceByteCount > 0, sourceByteCount <= Limits.answerTextMaxBytes else { return [] }
        return source.utf8.withContiguousStorageIfAvailable { parse($0, sourceByteCount: sourceByteCount) } ?? []
    }

    /// Materializes one inline card only after its caller reserves source and output bytes in the shared budget.
    public static func decodeInline(_ card: FileCard, from source: String) throws -> Data {
        try Task.checkCancellation()
        let sourceByteCount = source.utf8.count
        guard sourceByteCount <= Limits.answerTextMaxBytes,
              sourceByteCount == card.sourceByteCount,
              case .inlineSource(let payloadRange, let encoding, _) = card.kind else {
            throw FileCardDecodeError.invalidSource
        }
        guard let bytes = try source.utf8.withContiguousStorageIfAvailable({ buffer in
            try materialize(payloadRange, encoding: encoding, expectedSize: card.sizeBytes, in: buffer)
        }) else { throw FileCardDecodeError.invalidSource }
        return bytes
    }

    /// Parses contiguous answer bytes without copying the source or decoding file contents.
    private static func parse(_ bytes: UnsafeBufferPointer<UInt8>, sourceByteCount: Int) -> [FileCard] {
        guard let lines = sourceLines(bytes) else { return [] }
        var cards: [(offset: Int, card: FileCard)] = []
        var excluded: [Range<Int>] = []
        var fallbackNumber = 0
        var lineIndex = 0

        while lineIndex < lines.count {
            guard let opening = parseFenceOpening(bytes, line: lines[lineIndex]) else {
                lineIndex += 1
                continue
            }
            let openIndex = lineIndex
            var closeIndex: Int?
            if openIndex + 1 < lines.count {
                for candidate in (openIndex + 1)..<lines.count where isClosingFence(bytes, line: lines[candidate], opening: opening) {
                    closeIndex = candidate
                    break
                }
            }
            guard let closeIndex else {
                excluded.append(lines[openIndex].start..<bytes.count)
                break
            }

            let blockRange = lines[openIndex].start..<lines[closeIndex].end
            excluded.append(blockRange)
            let bodyStart = lines[openIndex].nextStart
            let bodyEnd = lines[closeIndex].start
            let sourceType = opening.info.hasPrefix("file:") ? "file" :
                (opening.info == "base64" || opening.info.hasPrefix("base64 ")) ? "base64" : nil
            if let sourceType {
                fallbackNumber += 1
                let rawName = sourceType == "file" ? String(opening.info.dropFirst(5)).trimmingCharacters(in: .whitespaces) : filename(inBase64Info: opening.info)
                let name = sanitizedFileName(rawName ?? "file-\(fallbackNumber).bin", fallback: "file-\(fallbackNumber).bin")
                let card: FileCard
                if opening.infoTruncated {
                    card = FileCard(id: identity(type: sourceType, range: blockRange), kind: .invalid("This file block header is too long."), fileName: name)
                } else if sourceType == "file" {
                    if FileSuffixes.isAllowed((name as NSString).pathExtension.isEmpty ? "" : ".\((name as NSString).pathExtension)") {
                        let payloadRange = bodyStart..<max(bodyStart, bodyEnd)
                        card = FileCard(id: identity(type: sourceType, range: blockRange),
                                        kind: .inlineSource(payloadRange: payloadRange, encoding: .raw, mimeType: mimeType(for: name)),
                                        fileName: name, sizeBytes: Int64(payloadRange.count), sourceByteCount: sourceByteCount)
                    } else {
                        card = FileCard(id: identity(type: sourceType, range: blockRange), kind: .invalid("This filename extension is not supported."), fileName: name)
                    }
                } else if !FileSuffixes.isAllowed((name as NSString).pathExtension.isEmpty ? "" : ".\((name as NSString).pathExtension)") {
                    card = FileCard(id: identity(type: sourceType, range: blockRange), kind: .invalid("This filename extension is not supported."), fileName: name)
                } else if let decodedSize = decodedBase64Size(bytes, range: bodyStart..<max(bodyStart, bodyEnd)) {
                    card = FileCard(id: identity(type: sourceType, range: blockRange),
                                    kind: .inlineSource(payloadRange: bodyStart..<max(bodyStart, bodyEnd), encoding: .base64, mimeType: mimeType(for: name)),
                                    fileName: name, sizeBytes: Int64(decodedSize), sourceByteCount: sourceByteCount)
                } else {
                    card = FileCard(id: identity(type: sourceType, range: blockRange), kind: .invalid("This base64 file block is invalid or exceeds the 32 MiB limit."), fileName: name)
                }
                cards.append((lines[openIndex].start, card))
            }
            lineIndex = closeIndex + 1
            if cards.count >= maximumCards { return cards.sorted { $0.offset < $1.offset }.map(\.card) }
        }

        let scanExclusions = mergedRanges(excluded + inlineCodeRanges(bytes, excluding: excluded))
        appendDataURICards(bytes: bytes, excluded: scanExclusions, fallbackNumber: &fallbackNumber,
                           sourceByteCount: sourceByteCount, cards: &cards)
        appendURLCards(bytes: bytes, excluded: scanExclusions, fallbackNumber: &fallbackNumber, cards: &cards)
        return cards.sorted { $0.offset < $1.offset }.prefix(maximumCards).map(\.card)
    }

    /// Returns the source lines with exact UTF-8 byte offsets for stable IDs.
    private static func sourceLines(_ bytes: UnsafeBufferPointer<UInt8>) -> [SourceLine]? {
        var lines: [SourceLine] = []
        var start = 0
        for index in bytes.indices where bytes[index] == 0x0A {
            guard lines.count < maximumLines else { return nil }
            let end = index + 1
            var contentEnd = index
            if contentEnd > start, bytes[contentEnd - 1] == 0x0D { contentEnd -= 1 }
            lines.append(SourceLine(start: start, contentStart: start, contentEnd: contentEnd, end: end, nextStart: end))
            start = end
        }
        if start < bytes.count || lines.isEmpty {
            guard lines.count < maximumLines else { return nil }
            var contentEnd = bytes.count
            if contentEnd > start, bytes[contentEnd - 1] == 0x0D { contentEnd -= 1 }
            lines.append(SourceLine(start: start, contentStart: start, contentEnd: contentEnd, end: bytes.count, nextStart: bytes.count))
        }
        return lines
    }

    /// Parses a Markdown fence and copies only its small, bounded info string.
    private static func parseFenceOpening(_ bytes: UnsafeBufferPointer<UInt8>, line: SourceLine) -> Fence? {
        var index = line.contentStart
        while index < line.contentEnd, bytes[index] == 0x20, index - line.contentStart < 4 { index += 1 }
        guard index - line.contentStart <= 3, index < line.contentEnd,
              (bytes[index] == 0x60 || bytes[index] == 0x7E) else { return nil }
        let marker = bytes[index]
        let start = index
        while index < line.contentEnd, bytes[index] == marker { index += 1 }
        guard index - start >= 3 else { return nil }
        let infoStart = trimLeadingWhitespace(bytes, from: index, to: line.contentEnd)
        let infoEnd = trimTrailingWhitespace(bytes, from: infoStart, to: line.contentEnd)
        if marker == 0x60, (infoStart..<infoEnd).contains(where: { bytes[$0] == 0x60 }) { return nil }
        let copiedEnd = min(infoEnd, infoStart + maximumFenceInfoBytes)
        let info = String(decoding: bytes[infoStart..<copiedEnd], as: UTF8.self)
        return Fence(marker: marker, length: index - start, info: info, infoTruncated: infoEnd - infoStart > maximumFenceInfoBytes)
    }

    /// Recognizes a matching closing fence that contains only trailing horizontal whitespace.
    private static func isClosingFence(_ bytes: UnsafeBufferPointer<UInt8>, line: SourceLine, opening: Fence) -> Bool {
        var index = line.contentStart
        while index < line.contentEnd, bytes[index] == 0x20, index - line.contentStart < 4 { index += 1 }
        guard index - line.contentStart <= 3, index < line.contentEnd, bytes[index] == opening.marker else { return false }
        let start = index
        while index < line.contentEnd, bytes[index] == opening.marker { index += 1 }
        guard index - start >= opening.length else { return false }
        while index < line.contentEnd {
            guard bytes[index] == 0x20 || bytes[index] == 0x09 else { return false }
            index += 1
        }
        return true
    }

    /// Trims the bounded ASCII whitespace accepted around Markdown fence info strings.
    private static func trimLeadingWhitespace(_ bytes: UnsafeBufferPointer<UInt8>, from start: Int, to end: Int) -> Int {
        var index = start
        while index < end && (bytes[index] == 0x20 || bytes[index] == 0x09) { index += 1 }
        return index
    }

    /// Trims trailing horizontal whitespace without allocating a line string.
    private static func trimTrailingWhitespace(_ bytes: UnsafeBufferPointer<UInt8>, from start: Int, to end: Int) -> Int {
        var index = end
        while index > start && (bytes[index - 1] == 0x20 || bytes[index - 1] == 0x09) { index -= 1 }
        return index
    }

    /// Finds an optional basename carried by the base64 fence info string.
    private static func filename(inBase64Info info: String) -> String? {
        for field in info.split(whereSeparator: \.isWhitespace).dropFirst() {
            if field.lowercased().hasPrefix("filename=") {
                return String(field.dropFirst("filename=".count))
            }
        }
        return nil
    }

    /// Counts strict base64 output bytes without creating an encoded or decoded copy.
    private static func decodedBase64Size(_ bytes: UnsafeBufferPointer<UInt8>, range: Range<Int>) -> Int? {
        let encodedLimit = ((Limits.base64DecodeMaxBytes + 2) / 3) * 4
        var encodedCount = 0
        var decodedCount = 0
        var quartet: [UInt8] = []
        quartet.reserveCapacity(4)
        var paddingStarted = false
        for index in range {
            let byte = bytes[index]
            if byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D { continue }
            guard encodedCount < encodedLimit else { return nil }
            if byte == 0x3D {
                paddingStarted = true
                guard quartet.count == 2 || quartet.count == 3 else { return nil }
                quartet.append(64)
            } else {
                guard !paddingStarted,
                      let sextet = base64Sextet(byte) else { return nil }
                quartet.append(sextet)
            }
            encodedCount += 1
            guard quartet.count == 4 else { continue }
            guard quartet[0] < 64, quartet[1] < 64 else { return nil }
            if quartet[2] == 64 {
                guard quartet[3] == 64, quartet[1] & 0x0F == 0 else { return nil }
                decodedCount += 1
            } else if quartet[3] == 64 {
                guard quartet[2] & 0x03 == 0 else { return nil }
                decodedCount += 2
            } else {
                decodedCount += 3
            }
            guard decodedCount <= Limits.base64DecodeMaxBytes else { return nil }
            quartet.removeAll(keepingCapacity: true)
        }
        guard encodedCount > 0, encodedCount.isMultiple(of: 4), quartet.isEmpty else { return nil }
        return decodedCount
    }

    /// Produces just the selected payload after its caller has reserved the estimated materialization peak.
    private static func materialize(
        _ range: Range<Int>,
        encoding: FileCardEncoding,
        expectedSize: Int64?,
        in bytes: UnsafeBufferPointer<UInt8>
    ) throws -> Data {
        guard range.lowerBound >= bytes.startIndex, range.upperBound <= bytes.endIndex,
              let expectedSize, expectedSize >= 0, expectedSize <= Int64(Limits.base64DecodeMaxBytes) else {
            throw FileCardDecodeError.invalidSource
        }
        try Task.checkCancellation()
        let expected = Int(expectedSize)
        switch encoding {
        case .raw:
            guard range.count == expected else { throw FileCardDecodeError.invalidSource }
            let output = Data(bytes[range])
            try Task.checkCancellation()
            return output
        case .base64:
            guard decodedBase64Size(bytes, range: range) == expected else { throw FileCardDecodeError.invalidSource }
            var output = Data()
            output.reserveCapacity(expected)
            var quartet: [UInt8] = []
            quartet.reserveCapacity(4)
            for index in range {
                if (index & 0xFFFF) == 0 { try Task.checkCancellation() }
                let byte = bytes[index]
                if byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D { continue }
                if byte == 0x3D { quartet.append(64) }
                else if let sextet = base64Sextet(byte) { quartet.append(sextet) }
                else { throw FileCardDecodeError.invalidSource }
                guard quartet.count == 4 else { continue }
                output.append((quartet[0] << 2) | (quartet[1] >> 4))
                if quartet[2] < 64 {
                    output.append((quartet[1] << 4) | (quartet[2] >> 2))
                    if quartet[3] < 64 { output.append((quartet[2] << 6) | quartet[3]) }
                }
                quartet.removeAll(keepingCapacity: true)
            }
            guard quartet.isEmpty, output.count == expected else { throw FileCardDecodeError.invalidSource }
            try Task.checkCancellation()
            return output
        }
    }

    /// Maps one base64 ASCII byte to its six-bit value.
    private static func base64Sextet(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 0x41...0x5A: byte - 0x41
        case 0x61...0x7A: byte - 0x61 + 26
        case 0x30...0x39: byte - 0x30 + 52
        case 0x2B: 62
        case 0x2F: 63
        default: nil
        }
    }

    /// Creates lazy data-URI cards while excluding code spans and avoiding payload copies.
    private static func appendDataURICards(bytes: UnsafeBufferPointer<UInt8>, excluded: [Range<Int>], fallbackNumber: inout Int,
                                            sourceByteCount: Int,
                                            cards: inout [(offset: Int, card: FileCard)]) {
        var index = 0
        var excludedIndex = 0
        while index + 5 < bytes.count, cards.count < maximumCards {
            if skipExcluded(at: &index, ranges: excluded, nextRangeIndex: &excludedIndex) { continue }
            guard starts(bytes, at: index, with: "data:") else { index += 1; continue }
            let end = trimmedTokenEnd(bytes, from: index)
            guard let comma = (index + 5..<end).first(where: { bytes[$0] == 0x2C }) else { index = end; continue }
            let header = String(decoding: bytes[(index + 5)..<comma], as: UTF8.self).lowercased()
            let fields = header.split(separator: ";", omittingEmptySubsequences: false)
            guard fields.dropFirst().contains(where: { $0 == "base64" }) else { index = end; continue }
            let mime = String(fields.first ?? "")
            guard allowedDataMIMEs.contains(mime) else { index = end; continue }
            let payloadRange = (comma + 1)..<end
            guard let decodedSize = decodedBase64Size(bytes, range: payloadRange) else {
                fallbackNumber += 1
                let name = "file-\(fallbackNumber).\(fileExtension(for: mime))"
                cards.append((index, FileCard(id: identity(type: "data-uri", range: index..<end),
                                              kind: .invalid("This data URI is invalid or exceeds the 32 MiB limit."), fileName: name)))
                index = end
                continue
            }
            fallbackNumber += 1
            let name = "file-\(fallbackNumber).\(fileExtension(for: mime))"
            let range = index..<end
            let card = FileCard(id: identity(type: "data-uri", range: range),
                                kind: .inlineSource(payloadRange: payloadRange, encoding: .base64, mimeType: mime),
                                fileName: name, sizeBytes: Int64(decodedSize), sourceByteCount: sourceByteCount)
            cards.append((index, card))
            index = end
        }
    }

    /// Adds allowlisted HTTP(S) paths without sending requests or exposing query strings as filenames.
    private static func appendURLCards(bytes: UnsafeBufferPointer<UInt8>, excluded: [Range<Int>], fallbackNumber: inout Int,
                                       cards: inout [(offset: Int, card: FileCard)]) {
        var index = 0
        var excludedIndex = 0
        while index < bytes.count, cards.count < maximumCards {
            if skipExcluded(at: &index, ranges: excluded, nextRangeIndex: &excludedIndex) { continue }
            let isHTTP = starts(bytes, at: index, with: "https://") || starts(bytes, at: index, with: "http://")
            guard isHTTP else { index += 1; continue }
            let trimmedEnd = trimmedTokenEnd(bytes, from: index)
            guard trimmedEnd > index else { index += 1; continue }
            guard trimmedEnd - index <= maximumURLBytes else { index = trimmedEnd; continue }
            let raw = String(decoding: bytes[index..<trimmedEnd], as: UTF8.self)
            guard let components = URLComponents(string: raw),
                  let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
                  let host = components.host, !host.isEmpty,
                  components.user == nil, components.password == nil,
                  let url = components.url,
                  let decodedPath = components.path.removingPercentEncoding,
                  FileSuffixes.isAllowed(decodedPath) else { index = trimmedEnd; continue }
            let suggested = URL(fileURLWithPath: decodedPath).lastPathComponent
            fallbackNumber += 1
            let name = sanitizedFileName(suggested, fallback: "file-\(fallbackNumber).\(URL(fileURLWithPath: decodedPath).pathExtension)")
            let range = index..<trimmedEnd
            cards.append((index, FileCard(id: identity(type: "url", range: range), kind: .remote(url), fileName: name)))
            index = trimmedEnd
        }
    }

    /// Finds the end of a URL or data URI token at a conservative Markdown delimiter.
    private static func tokenEnd(_ bytes: UnsafeBufferPointer<UInt8>, from start: Int) -> Int {
        var index = start
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D || byte == 0x3C || byte == 0x3E ||
                byte == 0x22 || byte == 0x27 || byte == 0x60 { break }
            index += 1
        }
        return index
    }

    /// Drops Markdown punctuation commonly adjacent to a plain link or data URI.
    private static func trimmedTokenEnd(_ bytes: UnsafeBufferPointer<UInt8>, from start: Int) -> Int {
        var end = tokenEnd(bytes, from: start)
        while end > start, let last = bytes[safe: end - 1], ".,;:!?)]}".utf8.contains(last) { end -= 1 }
        return end
    }

    /// Tests an ASCII prefix at one UTF-8 byte offset without decoding surrounding answer text.
    private static func starts(_ bytes: UnsafeBufferPointer<UInt8>, at index: Int, with prefix: String) -> Bool {
        let expected = prefix.utf8
        guard index >= 0, index + expected.count <= bytes.count else { return false }
        for (offset, byte) in expected.enumerated() where bytes[index + offset] != byte { return false }
        return true
    }

    /// Advances one sorted fence-range cursor so scanning answer bytes remains linear.
    private static func skipExcluded(at index: inout Int, ranges: [Range<Int>], nextRangeIndex: inout Int) -> Bool {
        while nextRangeIndex < ranges.count && ranges[nextRangeIndex].upperBound <= index {
            nextRangeIndex += 1
        }
        guard nextRangeIndex < ranges.count, ranges[nextRangeIndex].contains(index) else { return false }
        index = ranges[nextRangeIndex].upperBound
        nextRangeIndex += 1
        return true
    }

    /// Excludes Markdown inline code spans so examples in code do not become downloadable cards.
    private static func inlineCodeRanges(_ bytes: UnsafeBufferPointer<UInt8>, excluding blockRanges: [Range<Int>]) -> [Range<Int>] {
        var index = 0
        var blockIndex = 0
        var openingByWidth: [Int: Int] = [:]
        var spans: [Range<Int>] = []
        while index < bytes.count {
            if skipExcluded(at: &index, ranges: blockRanges, nextRangeIndex: &blockIndex) {
                openingByWidth.removeAll(keepingCapacity: true)
                continue
            }
            guard bytes[index] == 0x60 else { index += 1; continue }
            let start = index
            while index < bytes.count, bytes[index] == 0x60 { index += 1 }
            let width = index - start
            if let opening = openingByWidth.removeValue(forKey: width) {
                spans.append(opening..<index)
                if spans.count > maximumInlineCodeRanges { return [0..<bytes.count] }
            } else {
                openingByWidth[width] = start
            }
        }
        return spans
    }

    /// Sorts and coalesces code ranges for the linear card scanners.
    private static func mergedRanges(_ ranges: [Range<Int>]) -> [Range<Int>] {
        let ordered = ranges.sorted { $0.lowerBound < $1.lowerBound }
        var merged: [Range<Int>] = []
        for range in ordered {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    /// Sanitizes any model-provided path into a basename and applies the production character ceiling.
    private static func sanitizedFileName(_ raw: String, fallback: String) -> String {
        let basename = raw.replacingOccurrences(of: "\\", with: "/").split(separator: "/", omittingEmptySubsequences: true).last.map(String.init) ?? ""
        let safe = String(basename.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !safe.isEmpty, safe != ".", safe != ".." else { return fallback }
        return String(safe.prefix(Limits.maxCardFileNameChars))
    }

    /// Derives an accurate MIME value from a small safe extension mapping when one is known.
    private static func mimeType(for name: String) -> String? {
        let ext = (name as NSString).pathExtension.lowercased()
        return mimeByExtension[ext]
    }

    /// Maps supported data-URI MIME values to safe extensions.
    private static func fileExtension(for mime: String) -> String { extensionByMIME[mime] ?? "bin" }

    /// Encodes the card kind and original UTF-8 source offsets into its stable identity.
    private static func identity(type: String, range: Range<Int>) -> String { "\(type):\(range.lowerBound):\(range.upperBound)" }

    private static let allowedDataMIMEs: Set<String> = Set(extensionByMIME.keys)
    private static let extensionByMIME: [String: String] = [
        "text/plain": "txt", "text/markdown": "md", "application/json": "json", "text/csv": "csv",
        "application/pdf": "pdf", "image/png": "png", "image/jpeg": "jpg", "image/webp": "webp", "image/gif": "gif"
    ]
    private static let mimeByExtension: [String: String] = Dictionary(
        uniqueKeysWithValues: extensionByMIME.filter { $0.value != "jpg" }.map { ($0.value, $0.key) } + [("jpeg", "image/jpeg")]
    )
}

/// One UTF-8 source line plus its byte positions for parsing completed fences.
private struct SourceLine {
    let start: Int
    let contentStart: Int
    let contentEnd: Int
    let end: Int
    let nextStart: Int
}

/// Markdown fence marker, minimum closing width, and bounded user-provided info string.
private struct Fence {
    let marker: UInt8
    let length: Int
    let info: String
    let infoTruncated: Bool
}

private extension Collection where Index == Int {
    /// Returns a byte at an integer index only when it is inside the collection.
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
