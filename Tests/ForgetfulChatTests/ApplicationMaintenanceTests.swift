// ApplicationMaintenanceTests.swift — regression coverage for committed settings, card parsing and explicit-save support.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Checks privacy and visible application maintenance contracts with synthetic content and transports only.
@Suite(.serialized)
@MainActor
struct ApplicationMaintenanceTests {
    /// Keeps parser, explicit download and generated-image save caps aligned with SPEC §3.5.
    @Test
    func fileAndImageSaveLimitsMatchSpecification() {
        let expected = 32 * 1024 * 1024
        #expect(FileCardParser.maximumDecodedBytes == expected)
        #expect(FileCardParser.maximumRemoteDownloadBytes == expected)
        #expect(ImagePart.maximumSaveBytes == expected)
    }

    /// Parses only completed file fences and allowlisted URL suffixes with stable source-range IDs.
    @Test
    func fileCardParserFindsCompanionsWithoutFetchingOrDuplicating() throws {
        let answer = """
        ```file: report.txt
        one line
        ```
        ```base64 filename=note.txt
        aGVs bG8=
        ```
        [report](https://assets.example.invalid/manual.pdf?synthetic-secret=wire-only).
        `https://assets.example.invalid/inline-code.txt`
        ```swift
        let file = "https://assets.example.invalid/hidden.txt"
        ```
        ```file: unfinished.txt
        hidden
        """

        let first = FileCardParser.parse(answer)
        let second = FileCardParser.parse(answer)
        #expect(first.map(\.id) == second.map(\.id))
        #expect(first.count == 3)
        #expect(first.map(\.fileName) == ["report.txt", "note.txt", "manual.pdf"])
        guard case .inlineSource(_, .raw, _) = first[0].kind,
              case .inlineSource(_, .base64, _) = first[1].kind,
              case .remote(let url) = first[2].kind else {
            Issue.record("Expected two lazy inline cards and one deferred URL card.")
            return
        }
        #expect(first[0].sizeBytes == Int64("one line\n".utf8.count))
        #expect(first[1].sizeBytes == 5)
        #expect(url.absoluteString.contains("synthetic-secret=wire-only"))
        #expect(first[2].fileName == "manual.pdf")
    }

    /// Keeps malformed base64 visible as a bounded card error and ignores unsupported URL schemes.
    @Test
    func fileCardParserRejectsMalformedDataAndUnsupportedSchemes() {
        let answer = """
        ```base64 filename=bad.txt
        %%not base64%%
        ```
        ftp://files.example.invalid/archive.zip
        """
        let cards = FileCardParser.parse(answer)
        #expect(cards.count == 1)
        #expect(cards[0].fileName == "bad.txt")
        if case .invalid(let reason) = cards[0].kind {
            #expect(reason.contains("invalid"))
            #expect(!reason.contains("not base64"))
        } else {
            Issue.record("Invalid base64 should produce an explanatory card.")
        }
    }

    /// Decodes supported data URIs while trimming adjacent Markdown punctuation.
    @Test
    func fileCardParserDecodesDataURIs() {
        let cards = FileCardParser.parse("Download data:text/plain;base64,aGVsbG8=.")
        #expect(cards.count == 1)
        #expect(cards.first?.fileName == "file-1.txt")
        if let card = cards.first, case .inlineSource(_, .base64, let mimeType) = card.kind {
            #expect(card.sizeBytes == 5)
            #expect(mimeType == "text/plain")
        } else {
            Issue.record("A supported data URI should produce a lazy inline card.")
        }
    }

    /// Materializes one selected base64 card only while its known output size is reserved.
    @Test
    func inlineCardMaterializesUnderSharedBudgetAndReleases() async throws {
        let source = "```base64 filename=note.txt\naGVsbG8=\n```"
        let card = try #require(FileCardParser.parse(source).first)
        let size = try #require(card.sizeBytes)
        let materializationPeak = Int64(card.sourceByteCount) + max(1, size)
        let budget = MemoryBudget()
        let blocker = try await budget.reserveOperationPeak(bytes: Int64(Limits.sessionPayloadBudgetBytes) - materializationPeak + 1)
        do {
            _ = try await budget.reserveSaveMaterialization(bytes: materializationPeak)
            Issue.record("An inline save reservation exceeded the shared session ceiling.")
        } catch BudgetError.overBudget {
            // Existing session use and explicit-save decode peak share one ceiling.
        }
        await budget.release(blocker)
        let reservation = try await budget.reserveSaveMaterialization(bytes: materializationPeak)

        var bytes = try FileCardParser.decodeInline(card, from: source)
        #expect(String(decoding: bytes, as: UTF8.self) == "hello")
        #expect(await budget.reservedBytes == materializationPeak)
        bytes.removeAll(keepingCapacity: false)
        await budget.release(reservation)

        #expect(await budget.reservedBytes == 0)
    }

    /// Asset admission follows the configured endpoint scheme, retaining loopback and HTTPS downgrade protection.
    @Test
    func assetSaveURLPolicyAllowsLoopbackWithoutRemoteHTTPPermission() throws {
        let endpoint = try #require(URL(string: "http://127.0.0.1:8899/v1"))
        for host in ["127.0.0.1", "localhost", "[::1]"] {
            let asset = try #require(URL(string: "http://\(host):8899/image.png"))
            #expect(RequestCoordinator.isValidSaveAssetURL(
                asset, originatingEndpoint: endpoint, permitsInsecureHTTP: false))
        }
        let remote = try #require(URL(string: "http://example.invalid/image.png"))
        #expect(!RequestCoordinator.isValidSaveAssetURL(
            remote, originatingEndpoint: endpoint, permitsInsecureHTTP: false))
        let secure = try #require(URL(string: "https://example.invalid/v1"))
        let remoteEndpoint = try #require(URL(string: "http://example.invalid/v1"))
        #expect(RequestCoordinator.isValidSaveAssetURL(
            remote, originatingEndpoint: remoteEndpoint, permitsInsecureHTTP: false))
        #expect(!RequestCoordinator.isValidSaveAssetURL(
            remote, originatingEndpoint: secure, permitsInsecureHTTP: true))
        let local = try #require(URL(string: "http://127.0.0.1:8899/image.png"))
        #expect(!RequestCoordinator.isValidSaveAssetURL(
            local, originatingEndpoint: secure, permitsInsecureHTTP: true))
    }

    /// Writes only selected bytes, replaces a regular target atomically, and leaves no sibling temp file.
    @Test
    func atomicAssetWriterReplacesOnlyTheChosenFileWithPrivateMode() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ForgetfulChat-SaveTest-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let target = directory.appendingPathComponent("chosen.txt")
        try Data("old synthetic bytes".utf8).write(to: target)

        try AtomicAssetWriter.write(Data("new synthetic bytes".utf8), to: target)

        #expect(try Data(contentsOf: target) == Data("new synthetic bytes".utf8))
        let attributes = try FileManager.default.attributesOfItem(atPath: target.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["chosen.txt"])
    }

    /// Refuses a symlinked destination rather than following it to another file.
    @Test
    func atomicAssetWriterRefusesSymlinkDestination() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ForgetfulChat-SymlinkSaveTest-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let outside = directory.appendingPathComponent("outside.txt")
        let link = directory.appendingPathComponent("chosen.txt")
        try Data("outside synthetic bytes".utf8).write(to: outside)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)

        do {
            try AtomicAssetWriter.write(Data("replacement".utf8), to: link)
            Issue.record("A symlink destination was accepted.")
        } catch let error as AssetSaveError {
            #expect(error.localizedDescription == "Choose a regular file destination.")
        } catch {
            Issue.record("The symlink produced an unexpected save error.")
        }
        #expect(try Data(contentsOf: outside) == Data("outside synthetic bytes".utf8))
    }

    /// Holds explicit remote-save bytes in the shared memory account until the Save flow releases them.
    @Test
    func explicitFileFetchUsesAndReleasesSharedBudget() async throws {
        let url = try #require(URL(string: "https://assets.example.invalid/manual.pdf?synthetic-signature=value"))
        let endpoint = try #require(URL(string: "https://api.example.invalid/v1"))
        let budget = MemoryBudget()
        let transfer = RecordingSaveAssetTransfer(bytes: Data("synthetic pdf bytes".utf8), finalURL: url)
        let coordinator = RequestCoordinator(transport: ScriptedTransport(response: CoordinatorScriptedResponse(chunks: [])),
                                             assetTransfer: transfer, budget: budget)

        let result = try await coordinator.fetchAssetForSave(url: url, maxBytes: FileCardParser.maximumRemoteDownloadBytes,
                                                              originatingEndpoint: endpoint)

        #expect(result.bytes == Data("synthetic pdf bytes".utf8))
        #expect(await budget.reservedBytes == Int64(FileCardParser.maximumRemoteDownloadBytes))
        #expect(await transfer.requestCount() == 1)
        await coordinator.releaseAssetForSave(result)
        #expect(await budget.reservedBytes == 0)
    }

    /// Runs the explicit provider test through a scripted local transport and stores no chat response.
    @Test
    func providerConnectionTestUsesSyntheticRequestAndNoChatState() async throws {
        let model = ModelEntry(id: "synthetic-connection-test-model", chat: .supported)
        var provider = ProviderConfig(name: "Synthetic connection provider", baseURL: "https://api.example.invalid/v1")
        provider.models = [model]
        provider.selectedModelID = model.id
        var settings = AppSettings.initial
        settings.providers = [provider]
        let event = #"data: {"choices":[{"index":0,"delta":{"content":"OK"},"finish_reason":"stop"}]}"# + "\r\n\r\ndata: [DONE]\r\n\r\n"
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: [CoordinatorScriptedChunk(data: Data(event.utf8))]))
        let coordinator = RequestCoordinator(transport: transport, assetTransfer: nil)
        let tester = ProviderConnectionTest(coordinator: coordinator)

        let result = await tester.run(provider: provider, settings: settings)

        #expect(result == .succeeded)
        #expect(transport.requests.count == 1)
        #expect(transport.requests[0].method == "POST")
        #expect(String(decoding: transport.requests[0].body ?? Data(), as: UTF8.self).contains("Reply with exactly OK."))
    }

    /// Shows a synthetic request preview without networking and redacts credential-like JSON values.
    @Test
    func providerConnectionPreviewIsRedactedAndOffline() throws {
        let model = ModelEntry(id: "synthetic-preview-model", chat: .supported)
        var provider = ProviderConfig(name: "Synthetic preview provider", baseURL: "https://api.example.invalid/v1")
        provider.models = [model]
        provider.selectedModelID = model.id
        provider.parameters.extraJSON = #"{"clientSecret":"synthetic-preview-secret","quality":"high"}"#
        var settings = AppSettings.initial
        settings.providers = [provider]
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: []))
        let tester = ProviderConnectionTest(coordinator: RequestCoordinator(transport: transport, assetTransfer: nil))

        let preview = try #require(tester.preview(provider: provider, settings: settings))

        #expect(preview.url == "https://api.example.invalid/v1/chat/completions")
        #expect(preview.payload.contains("[redacted]"))
        #expect(!preview.payload.contains("synthetic-preview-secret"))
        #expect(preview.payload.contains("quality"))
        #expect(transport.requests.isEmpty)
    }

    /// Confirms the Settings draft can change appearance preview while committed values remain in force for requests.
    @Test
    func appearanceFacadePreviewsAndCancelRestoresCommittedValues() {
        var settings = AppSettings.initial
        settings.appearance.colorScheme = .dark
        let store = SettingsStore(repository: TestConfigRepository(settings))
        store.loadFromRepository()
        store.beginDraft()
        var appearance = store.appearanceValues
        appearance.colorScheme = "light"
        appearance.uiSize = 15
        store.updateAppearance(appearance)

        #expect(store.appearanceValues.colorScheme == "light")
        #expect(store.current.appearance == settings.appearance)
        #expect(store.draftSettings.appearance.uiSize == 15)
        store.cancelDraft()
        #expect(store.appearanceValues.colorScheme == "dark")
        #expect(store.appearanceValues.uiSize == 13)
        #expect(appColorScheme("dark") == .dark)
        #expect(appColorScheme("system") == nil)
    }
}

/// Records one explicit save fetch and returns fixed synthetic bytes without opening a socket.
private actor RecordingSaveAssetTransfer: AssetTransfer {
    private let bytes: Data
    private let finalURL: URL
    private var requests: [AssetRequest] = []

    /// Stores the canned local payload and final URL for one explicit Save test.
    init(bytes: Data, finalURL: URL) {
        self.bytes = bytes
        self.finalURL = finalURL
    }

    /// Records the request cap and returns the canned bytes.
    func fetch(_ request: AssetRequest) async throws -> AssetResult {
        requests.append(request)
        return AssetResult(bytes: bytes, contentType: "application/pdf", finalURL: finalURL)
    }

    /// Returns the number of explicit transfer calls received.
    func requestCount() -> Int { requests.count }
}

/// Loads an immutable settings fixture and records no disk effects for focused application tests.
private final class TestConfigRepository: ConfigRepository, @unchecked Sendable {
    private let settings: AppSettings

    /// Creates the read-only repository fixture.
    init(_ settings: AppSettings) { self.settings = settings }
    func load() -> ConfigLoadState { .loaded(settings) }
    func save(_ settings: AppSettings) async throws {}
    func resetToDefaults() async throws {}
    func cleanStaleTempFiles() {}
}
