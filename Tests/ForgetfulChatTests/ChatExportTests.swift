// ChatExportTests.swift — explicit offline export safety, completeness and portable filename regressions.
import Foundation
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Verifies user-requested export artifacts without opening a destination panel or personal data.
struct ChatExportTests {
    /// HTML retains all turns/thoughts/images and escapes hostile text without remote image fetching.
    @Test func offlineHTMLRetainsContentAndEscapesMarkup() throws {
        let bytes = Data([0, 1, 2, 3])
        let image = ImagePart(data: bytes, mimeType: "image/png", fileExtension: "png", pixelWidth: 1, pixelHeight: 1)
        let user = Message(id: UUID(), role: .user, parts: [.answer("<script>alert('x')</script>")], state: .completed)
        let assistant = Message(id: UUID(), role: .assistant,
            parts: [.thought("Visible thoughts & detail"), .answer("https://example.invalid/image.png"), .image(image)], state: .completed)
        let chat = fixture(messages: [user, assistant])
        let data = try ChatHTMLExporter.data(for: chat)
        let html = String(decoding: data, as: UTF8.self)
        #expect(html.contains("&lt;script&gt;"))
        #expect(!html.contains("<script>"))
        #expect(html.contains("Visible thoughts &amp; detail"))
        #expect(html.contains("data:image/png;base64,\(bytes.base64EncodedString())"))
        #expect(!html.contains("src=\"https:"))
        #expect(html.contains("default-src 'none'"))
        #expect(html.components(separatedBy: "<article>").count == 3)
        let estimated = try ChatHTMLExporter.maximumMaterializationBytes(for: chat)
        #expect(data.count <= estimated)
    }

    /// A conservative export limit fails explicitly rather than omitting content from a large chat.
    @Test func oversizedChatIsRejected() {
        let message = Message(id: UUID(), role: .user,
            parts: [.answer(String(repeating: "&", count: 23 * 1024 * 1024))], state: .completed)
        #expect(throws: ChatExportError.self) { try ChatHTMLExporter.maximumMaterializationBytes(for: fixture(messages: [message])) }
    }

    /// Suggested names have the requested second-resolution timestamp and no path separators.
    @Test func exportNamesUseChatAndTimestamp() {
        let date = Date(timeIntervalSince1970: 0)
        #expect(ExportFileName.make(chatName: "My/chat:name", extension: "html", date: date,
                                   timeZone: TimeZone(secondsFromGMT: 0)!) == "My_chat_name_700101000000.html")
        #expect(ExportFileName.make(chatName: "", extension: "txt", date: date,
                                   timeZone: TimeZone(secondsFromGMT: 0)!) == "Chat_700101000000.txt")
        #expect(ExportFileName.make(chatName: String(repeating: "🦋", count: 120), extension: "html").utf8.count <= 255)
    }

    /// Creates one RAM-only snapshot for deterministic export checks.
    private func fixture(messages: [Message]) -> Chat {
        Chat(id: UUID(), title: "Export <test>", manuallyNamed: false, providerID: nil,
             modelID: nil, systemOverride: nil, messages: messages,
             draft: ComposerState(text: "unsent draft is not a transcript turn", attachments: [], rejections: []))
    }
}
