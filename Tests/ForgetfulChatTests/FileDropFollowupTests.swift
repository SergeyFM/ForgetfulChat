// FileDropFollowupTests.swift — synthetic file intake, native drop routing and settings transaction regressions.
import AppKit
import PDFKit
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Exercises local files and a private pasteboard without providers or host settings.
@MainActor
struct FileDropFollowupTests {
    /// Dropped file URLs are attached without replacing the unfinished composer text.
    @Test func nativeEditorRoutesFileURLs() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let url = URL(fileURLWithPath: "/tmp/synthetic-drop.txt")
        board.writeObjects([url as NSURL])
        let view = ActionTextView()
        view.isEditable = true
        view.string = "Keep my draft"
        var received: [URL] = []
        view.onFilesDropped = { received = $0 }
        #expect(view.acceptFileDrop(from: board))
        #expect(received == [url])
        #expect(view.string == "Keep my draft")
    }

    /// A clean draft has nothing to save; editing and reverting a field changes the Save state accurately.
    @Test func settingsDetectEffectiveChanges() {
        let store = SettingsStore(repository: DropSettingsRepository(), initialSettings: .initial)
        #expect(!store.hasUnsavedChanges)
        store.beginDraft()
        #expect(!store.hasUnsavedChanges)
        store.updateDraft { $0.globalSystemPrompt = "Synthetic instruction" }
        #expect(store.hasUnsavedChanges)
        store.updateDraft { $0.globalSystemPrompt = "" }
        #expect(!store.hasUnsavedChanges)
        store.cancelDraft()
        #expect(!store.hasUnsavedChanges)
    }

    /// Text and PDF contents reach the existing text attachment representation, never a binary-base64 placeholder.
    @Test func textAndPDFContentsAreExtracted() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let textURL = root.appendingPathComponent("input.txt")
        try Data("TEXT_CANARY".utf8).write(to: textURL)
        // Use native attributed-text PDF output so the canary is selectable page text, not an annotation.
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 300))
        view.string = "PDF_CANARY"
        let pdfURL = root.appendingPathComponent("input.pdf")
        try view.dataWithPDF(inside: view.bounds).write(to: pdfURL)
        let result = await AttachmentProcessor().process([textURL, pdfURL])
        #expect(result.rejections.isEmpty)
        #expect(result.attachments.count == 2)
        for (attachment, marker) in zip(result.attachments, ["TEXT_CANARY", "PDF_CANARY"]) {
            guard case .text(_, let text, _) = attachment.kind else { Issue.record("Expected readable file text"); continue }
            #expect(text.contains(marker))
        }
        let provider = LocalProviderPresets.chat
        let message = Message(id: UUID(), role: .user, parts: [], state: .completed,
            imagePrompt: nil, requestSnapshot: nil, attachments: result.attachments)
        let chat = Chat(id: UUID(), title: "Synthetic", manuallyNamed: false, providerID: provider.id,
            modelID: provider.selectedModelID, systemOverride: nil, messages: [message],
            draft: ComposerState(text: "", attachments: [], rejections: []))
        let snapshot = try RequestBuilder().buildChatRequest(chat: chat, provider: provider, settings: LocalProviderPresets.settings)
        let request = String(decoding: try RequestBuilder().encode(snapshot.body), as: UTF8.self)
        #expect(request.contains("TEXT_CANARY"))
        #expect(request.contains("PDF_CANARY"))
        let blank = root.appendingPathComponent("scan.pdf")
        let scan = PDFDocument()
        scan.insert(PDFPage(), at: 0)
        try #require(scan.dataRepresentation()).write(to: blank)
        let rejected = await AttachmentProcessor().process([blank])
        #expect(rejected.attachments.isEmpty)
        #expect(rejected.rejections.first?.reason.contains("OCR") == true)
    }
}

/// No-op repository for isolated draft checks.
private struct DropSettingsRepository: ConfigRepository {
    /// Supplies an absent configuration.
    func load() -> ConfigLoadState { .absent }
    /// Accepts synthetic saves without disk writes.
    func save(_ settings: AppSettings) async throws {}
    /// Retains compatibility with the low-level repository contract.
    func resetToDefaults() async throws {}
    /// Owns no temporary settings files.
    func cleanStaleTempFiles() {}
}
