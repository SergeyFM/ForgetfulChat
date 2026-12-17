// OutputControlsTests.swift — calibrated speed, compact tables, vector-source admission and clear-chat regressions.
import AppKit
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Uses synthetic source and no-op storage; no provider, clipboard or user files are touched.
@MainActor
struct OutputControlsTests {
    /// The new coefficient maps the previous 22.5 estimate to 21 and survives settings encoding.
    @Test func calibratedTokenConversion() throws {
        let settings = AppSettings.initial
        #expect(abs(90 / settings.tokenCharactersPerToken - 21) < 0.000001)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded.tokenCharactersPerToken == settings.tokenCharactersPerToken)
    }

    /// Month columns shrink into the viewport while retaining readable widths for numeric day counts.
    @Test func yearTableFitsViewport() {
        let months = ["Month", "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        let widths = compactTableWidths(headerRow: months, rows: [["Days"] + Array(repeating: "31", count: 12), ["Sundays"] + Array(repeating: "5", count: 12)], font: .systemFont(ofSize: 15), available: 760)
        #expect(widths.count == 13)
        #expect(widths.allSatisfy { $0 >= 32 })
        let total: CGFloat = widths.reduce(CGFloat.zero, +) + 64
        #expect(total <= 760.01)
    }

    /// SVG and common source languages choose useful extensions without treating arbitrary labels as filenames.
    @Test func codeSaveExtensions() {
        #expect(CodeBlockFile.fileExtension(language: "xml", source: "<?xml version=\"1.0\"?><svg></svg>") == "svg")
        #expect(CodeBlockFile.fileExtension(language: "python", source: "print(1)") == "py")
        #expect(CodeBlockFile.fileExtension(language: "unknown/type", source: "hello") == "txt")
    }

    /// Explicit vector creation omits raster tools and retains the original provider provenance for Retry.
    @Test func vectorSourceDoesNotDelegate() throws {
        let engine = OutputEngine()
        let settings = LocalProviderPresets.settings
        let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: engine)
        let id = store.newChat()
        store.updateDraft(chatID: id) { $0.text = "generate a vector picture of a car" }
        #expect(store.send(chatID: id) == .started)
        let handle = try #require(engine.handles.last)
        #expect(handle.kind == .chat)
        #expect(handle.snapshot.body["tools"] == nil)
        #expect(handle.snapshot.matches(LocalProviderPresets.chat))
        let body = String(decoding: try RequestBuilder().encode(handle.snapshot.body), as: UTF8.self)
        #expect(body.contains("return SVG source"))
        #expect(!isVectorSourceRequest("Explain vector multiplication"))
        #expect(isVectorSourceRequest("/IMAGINE SVG CAR"))
    }

    /// Clearing removes old content and opens a different empty chat with its normal automatic name.
    @Test func clearStartsFreshChat() throws {
        var settings = LocalProviderPresets.settings
        settings.providers[0].models.append(ModelEntry(id: "other", isManual: true))
        let shell = AppShellModel(repository: OutputRepository(), initialSettings: settings)
        let old = shell.newChat()
        shell.chatsStore.setSelection(chatID: old, providerID: settings.providers[0].id, modelID: "other")
        shell.chatsStore.updateDraft(chatID: old) { $0.text = "Discard this draft" }
        let new = shell.clearChatAndStartNew(old)
        #expect(new != old)
        #expect(!shell.chatsStore.chats.contains { $0.id == old })
        let chat = try #require(shell.chatsStore.chats.first { $0.id == new })
        #expect(chat.modelID == "other")
        #expect(chat.title.hasPrefix("Chat "))
        #expect(chat.messages.isEmpty && chat.draft.text.isEmpty)
    }
}

/// Captures admissions for explicit vector request tests.
@MainActor private final class OutputEngine: OperationEngine {
    var handles: [OperationHandle] = []
    /// Records the operation without networking.
    func start(handle: OperationHandle, observer: any OperationObserver) { handles.append(handle) }
    /// Owns no transport work.
    func cancel(chatID: UUID) {}
}

/// Supplies absent settings and never writes to disk.
private struct OutputRepository: ConfigRepository {
    /// Selects the caller's injected defaults.
    func load() -> ConfigLoadState { .absent }
    /// Accepts synthetic saves without persistence.
    func save(_ settings: AppSettings) async throws {}
    /// Implements legacy repository compatibility.
    func resetToDefaults() async throws {}
    /// Owns no temporary files.
    func cleanStaleTempFiles() {}
}
