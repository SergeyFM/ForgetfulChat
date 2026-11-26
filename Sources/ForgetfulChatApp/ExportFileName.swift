// ExportFileName.swift — consistent privacy-safe suggested names for explicit chat/text/asset exports.
import Foundation

/// Builds portable basenames using the chat title and local-clock second precision.
enum ExportFileName {
    /// Removes separators/control characters while retaining a readable Unicode chat title.
    static func make(chatName: String, extension fileExtension: String, date: Date = Date(), timeZone: TimeZone = .current) -> String {
        let invalid = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\:*?\"<>|"))
        var title = String(chatName.unicodeScalars.map { invalid.contains($0) ? "_" : String($0) }.joined().prefix(120))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // APFS limits a component by encoded bytes, so long emoji titles need a byte-aware cap.
        while title.utf8.count > 200 { title.removeLast() }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyMMddHHmmss"
        let suffix = fileExtension.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(12)
        return "\(title.isEmpty || title == "." || title == ".." ? "Chat" : title)_\(formatter.string(from: date))"
            + (suffix.isEmpty ? "" : ".\(suffix)")
    }
}
