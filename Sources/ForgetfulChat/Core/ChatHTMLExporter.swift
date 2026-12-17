// ChatHTMLExporter.swift — explicit offline export of retained chat content, without files or network access.
import Foundation

/// A complete export is rejected rather than silently truncated when its bounded output is too large.
public enum ChatExportError: Error, LocalizedError {
    case tooLarge
    /// Explains the export limit without exposing conversation content.
    public var errorDescription: String? { "This chat is too large to export within the 128 MiB export limit." }
}

/// Produces one self-contained HTML document; raw provider text never becomes executable HTML.
public enum ChatHTMLExporter {
    /// Maximum encoded document bytes; an oversized export fails without omitting turns.
    public static let maximumBytes = 128 * 1024 * 1024

    /// Estimates worst-case escaped/base64 output before the UI reserves materialization memory.
    public static func maximumMaterializationBytes(for chat: Chat) throws -> Int64 {
        var estimate: Int64 = 16_384
        /// Adds a bounded contribution without integer overflow.
        func include(_ count: Int, multiplier: Int64 = 6) throws {
            let (scaled, overflow) = Int64(count).multipliedReportingOverflow(by: multiplier)
            let (next, additionOverflow) = estimate.addingReportingOverflow(scaled)
            guard !overflow, !additionOverflow, next <= maximumBytes else { throw ChatExportError.tooLarge }
            estimate = next
        }
        try include(chat.title.utf8.count)
        for message in chat.transcriptMessages {
            try Task.checkCancellation()
            try include(4096, multiplier: 1)
            if let prompt = message.candidatePrompt { try include(prompt.utf8.count) }
            for part in message.parts {
                switch part {
                case .thought(let text), .answer(let text): try include(text.utf8.count)
                case .error(let notice): try include(notice.message.utf8.count)
                case .image(let image): try include(image.data.count, multiplier: 2)
                }
            }
            for attachment in message.attachments {
                try include(attachment.photoCaption.utf8.count, multiplier: 12)
                switch attachment.kind {
                case .image(_, let bytes, _): try include(bytes.count, multiplier: 2)
                case .text(_, let text, _): try include(text.utf8.count)
                case .binary(_, let base64): try include(base64.utf8.count, multiplier: 1)
                case .note: try include(256, multiplier: 1)
                }
            }
        }
        return estimate
    }

    /// Renders every retained turn, thought, attachment, notice and image into an inert offline document.
    public static func data(for chat: Chat) throws -> Data {
        _ = try maximumMaterializationBytes(for: chat)
        var html = """
        <!doctype html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'">
        <title>\(escape(chat.title))</title><style>
        body{font:16px system-ui,sans-serif;line-height:1.5;margin:24px auto;padding:0 20px;max-width:1000px;color:#222;background:#fff}
        article{padding:12px 0;border-bottom:1px solid #ddd}h2{font-size:14px;color:#555;margin:0 0 6px}
        pre{white-space:pre-wrap;overflow-wrap:anywhere;font:inherit;margin:6px 0}.thoughts{color:#777;font-size:14px}
        .generation{border-left:2px solid #ddd;padding-left:10px;font-size:14px;color:#666}.generation strong{font-weight:400;font-size:12px}
        img{max-width:100%;height:auto}.notice{color:#a33}.attachment{border-left:2px solid #ddd;padding-left:12px}
        </style></head><body><h1>\(escape(chat.title))</h1>
        """
        for message in chat.transcriptMessages {
            try Task.checkCancellation()
            let destination = message.requestSnapshot.map { $0.operationKind == .image ? "You → Image model" : "You → LLM" }
            let role = (message.role == .user ? (destination ?? "You") : "Assistant") +
                (message.state == .queued ? " (Queued)" : "")
            html += "<article><h2>\(role)</h2>"
            for part in message.parts {
                switch part {
                case .thought(let text): html += "<section class=\"thoughts\"><strong>Thoughts</strong><pre>\(escape(text))</pre></section>"
                case .answer(let text): html += "<pre>\(escape(text))</pre>"
                case .error(let error): html += "<pre class=\"notice\">\(escape(error.message))</pre>"
                case .image(let image): html += imageTag(bytes: image.data, mime: image.mimeType, name: "Generated image")
                }
            }
            if let prompt = message.candidatePrompt {
                html += "<section class=\"generation\"><strong>Generation prompt</strong><pre>\(escape(prompt))</pre></section>"
            }
            for attachment in message.attachments {
                html += "<section class=\"attachment\">"
                if !attachment.isReferenceImage { html += "<strong>\(escape(attachment.fileName))</strong>" }
                switch attachment.kind {
                case .image(_, let bytes, let mime):
                    html += imageTag(bytes: bytes, mime: mime, name: attachment.fileName)
                    html += "<div>\(escape(attachment.photoCaption))</div>"
                case .text(_, let text, let truncated):
                    html += "<pre>\(escape(text))</pre>" + (truncated ? "<p>Attachment truncated during original intake.</p>" : "")
                case .binary(_, let base64):
                    html += "<a download=\"\(escape(attachment.fileName))\" href=\"data:application/octet-stream;base64,\(escape(base64))\">Download retained attachment</a>"
                case .note(_, let bytes): html += "<p>\(bytes) bytes; content was not retained during original intake.</p>"
                }
                html += "</section>"
            }
            html += "</article>"
            guard html.utf8.count <= maximumBytes else { throw ChatExportError.tooLarge }
        }
        html += "</body></html>"
        let result = Data(html.utf8)
        guard result.count <= maximumBytes else { throw ChatExportError.tooLarge }
        return result
    }

    /// Escapes all HTML-significant characters so selected text cannot insert markup or attributes.
    public static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    /// Embeds validated image bytes without a network URL or a sidecar file.
    private static func imageTag(bytes: Data, mime: String, name: String) -> String {
        "<img alt=\"\(escape(name))\" src=\"data:\(escape(mime));base64,\(bytes.base64EncodedString())\">"
    }
}
