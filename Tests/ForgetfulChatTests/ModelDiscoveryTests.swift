// ModelDiscoveryTests.swift — synthetic coverage for bounded model-list discovery and merging.
// All responses use ScriptedTransport so parsing, request policy and failure paths need no network.
import Foundation
import Testing
@testable import ForgetfulChat

struct ModelDiscoveryTests {
    /// Uses explicit metadata with arbitrary native names, normalizes none to Off, and rejects invalid declarations.
    @Test func reportedThinkingMetadata() async throws {
        let (client, _) = makeClient(body: #"{"data":[{"id":"native","reasoning_effort_levels":["none","deliberate"],"default_reasoning_effort":"deliberate"},{"id":"declared","thinking":{"format":"chatTemplate","levels":["off","on"],"defaultLevel":"on"}},{"id":"Qwen3.8-27B"},{"id":"invalid","reasoning_effort_levels":["high"],"thinking_format":"invented"},{"id":"duplicate","reasoning_effort_levels":["low","low"]}]}"#)
        var provider = ProviderConfig(baseURL: "https://models.example.test/v1")
        provider.models = [ModelEntry(id: "native", isManual: true)]
        provider.modelOverrides["native"] = ModelOverride(thinking: ThinkingSettings(format: .reasoningEffort, levels: [.off, .high], level: .high))
        let result = try await client.discover(provider: provider)
        #expect(result.models[0].isManual)
        #expect(result.models[0].reportedThinking?.levels.map(\.rawValue) == ["off", "deliberate"])
        #expect(result.models[0].reportedThinking?.effectiveLevel?.rawValue == "deliberate")
        #expect(result.models[1].reportedThinking?.format == .chatTemplate)
        #expect(result.models.dropFirst(2).allSatisfy { $0.reportedThinking == nil })
        provider.models = result.models
        #expect(provider.thinkingSettings(modelID: "native").effectiveLevel == .high)
    }

    /// Parses the default list envelope, keeps selection, and sends the configured bounded GET.
    @Test func testDefaultEnvelopeAndRequestContract() async throws {
        let body = #"{"object":"list","data":[{"id":"chat-alpha","object":"model","capabilities":{"chat":"supported","vision":false,"image_generation":true}}],"metadata":"ignored"}"#
        let (client, transport) = makeClient(body: body)
        var provider = ProviderConfig(baseURL: "https://models.example.test/v1")
        provider.models = [ModelEntry(id: "old-discovery"), ModelEntry(id: "manual", name: "Manual", isManual: true)]
        provider.selectedModelID = "manual"
        provider.customHeaders = [CustomHeader(name: "X-Discovery-Fixture", value: "synthetic")]

        let result = try await client.discover(provider: provider)
        #expect(result.models.map(\.id) == ["manual", "chat-alpha"])
        #expect(result.models.last?.chat == .supported)
        #expect(result.models.last?.vision == .unsupported)
        #expect(result.models.last?.imageGeneration == .supported)
        #expect(result.selectedModelID == "manual")
        #expect(result.selectedModelPresent)
        #expect(provider.models.map(\.id) == ["old-discovery", "manual"])

        let request = try #require(transport.requests.first)
        #expect(transport.requests.count == 1)
        #expect(request.url.absoluteString == "https://models.example.test/v1/models")
        #expect(request.method == "GET")
        #expect(request.headers["X-Discovery-Fixture"] == "synthetic")
        #expect(request.body == nil)
        #expect(request.firstByteTimeout == Double(provider.firstByteTimeoutSeconds))
        #expect(request.idleTimeout == Double(provider.idleTimeoutSeconds))
        #expect(request.totalTimeout == Double(provider.chatTotalTimeoutSeconds))
        #expect(request.maxBodyBytes == Limits.discoveryBodyMaxBytes)
        #expect(request.redirectPolicy == .sameOriginMax(3))
    }

    /// Parses a bare array only when the provider explicitly selects `$`.
    @Test func testBareArrayEnvelope() async throws {
        let (client, _) = makeClient(body: #"[{"id":"array-model"}]"#)
        var provider = ProviderConfig(baseURL: "https://models.example.test/v1")
        provider.modelListPath = "$"

        let result = try await client.discover(provider: provider)
        #expect(result.models.map(\.id) == ["array-model"])
        #expect(result.models[0].chat == .unknown)
    }

    /// Rejects unsupported envelope paths before issuing a request.
    @Test func testInvalidListPathDoesNotStartRequest() async {
        let (client, transport) = makeClient(body: #"{"data":[]}"#)
        var provider = ProviderConfig()
        provider.modelListPath = "items"

        #expect(await failure(from: client, provider: provider) == .invalidListPath)
        #expect(transport.requests.isEmpty)
    }

    /// Reports malformed JSON without including the response body in the error.
    @Test func testNonJSONBody() async {
        let (client, _) = makeClient(body: "synthetic-not-json")
        let provider = ProviderConfig()
        #expect(await failure(from: client, provider: provider) == .notJSON)
    }

    /// Treats an explicitly empty model array as a failed refresh, not a replacement list.
    @Test func testEmptyDataList() async {
        let (client, _) = makeClient(body: #"{"object":"list","data":[]}"#)
        var provider = ProviderConfig()
        provider.models = [ModelEntry(id: "keep-existing")]
        #expect(await failure(from: client, provider: provider) == .emptyList)
        #expect(provider.models.map(\.id) == ["keep-existing"])
    }

    /// Skips entries whose IDs are missing, empty or not strings while retaining valid IDs.
    @Test func testInvalidIDsAreSkipped() async throws {
        let body = #"{"data":[{"id":4},{"id":""},{},{"id":"valid-id"},{"id":"valid-two"}]}"#
        let (client, _) = makeClient(body: body)
        let result = try await client.discover(provider: ProviderConfig())
        #expect(result.models.map(\.id) == ["valid-id", "valid-two"])
    }

    /// Deduplicates IDs exactly, retaining the first occurrence and its metadata.
    @Test func testDuplicateDiscoveredIDsAreFirstWins() async throws {
        let body = #"{"data":[{"id":"same-id","name":"first"},{"id":"same-id","name":"second"}]}"#
        let (client, _) = makeClient(body: body)
        let result = try await client.discover(provider: ProviderConfig())
        #expect(result.models.count == 1)
        #expect(result.models[0].name == "first")
    }

    /// Keeps colliding manual entries unchanged and appends discovered-only IDs in stable order.
    @Test func testManualPrecedenceAndStableMerge() {
        let manual = ModelEntry(id: "manual-id", name: "manual name", vision: .supported, isManual: true)
        let oldDiscovered = ModelEntry(id: "existing-id", name: "old name", chat: .unknown)
        let stale = ModelEntry(id: "stale-id", name: "stale")
        let existing = [manual, oldDiscovered, stale]
        let incoming = [
            ModelEntry(id: "manual-id", name: "provider replacement"),
            ModelEntry(id: "existing-id", name: "latest name", chat: .supported, isManual: true),
            ModelEntry(id: "new-b"),
            ModelEntry(id: "new-a")
        ]

        let merged = ModelDiscovery.merge(existing: existing, discovered: incoming, selectedModelID: "stale-id")
        #expect(merged.map(\.id) == ["manual-id", "existing-id", "new-b", "new-a"])
        #expect(merged[0] == manual)
        #expect(merged[1].name == "latest name")
        #expect(!merged[1].isManual)
        #expect(existing == [manual, oldDiscovered, stale])
        #expect(incoming[1].isManual)
    }

    /// Replaces previously discovered metadata with current values and remains idempotent.
    @Test func testLatestDiscoveryWinsAndMergeIsIdempotent() {
        let existing = [ModelEntry(id: "persisted", name: "old", chat: .unknown)]
        let discovered = [ModelEntry(id: "persisted", name: "new", chat: .supported)]
        let merged = ModelDiscovery.merge(existing: existing, discovered: discovered, selectedModelID: "persisted")
        #expect(merged == [ModelEntry(id: "persisted", name: "new", chat: .supported)])
        #expect(ModelDiscovery.merge(existing: merged, discovered: discovered, selectedModelID: "persisted") == merged)
    }

    /// Exposes only the HTTP status for non-success responses, never an echoed body.
    @Test func testHTTPFailureIsSanitized() async {
        let (client, _) = makeClient(body: "synthetic private response content", status: 429)
        let error = await failure(from: client, provider: ProviderConfig())
        #expect(error == .http(429))
        #expect(error?.localizedDescription.contains("synthetic private response content") == false)
    }

    /// Maps the transport's incremental body-limit failure without changing provider state.
    @Test func testBodyTooLargeDoesNotReplaceExistingModels() async {
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(
            chunks: [],
            terminalError: TransportError.bodyTooLarge(Limits.discoveryBodyMaxBytes + 1)
        ))
        let client = ModelDiscovery(transport: transport)
        var provider = ProviderConfig()
        provider.models = [ModelEntry(id: "keep-on-failure", isManual: true)]
        let original = provider.models

        #expect(await failure(from: client, provider: provider) == .bodyTooLarge)
        #expect(provider.models == original)
    }

    /// Reports a missing selected ID without clearing the saved selection.
    @Test func testSelectionPresenceIsReportedWithoutClearingID() async throws {
        let (client, _) = makeClient(body: #"{"data":[{"id":"discovered-model"}]}"#)
        var provider = ProviderConfig()
        provider.selectedModelID = "selected-but-unavailable"

        let result = try await client.discover(provider: provider)
        #expect(result.selectedModelID == "selected-but-unavailable")
        #expect(!result.selectedModelPresent)
    }

    /// Rejects a response containing no usable IDs rather than replacing saved discoveries.
    @Test func testAllInvalidEntriesKeepExistingModels() async {
        let (client, _) = makeClient(body: #"{"data":[{"id":0},{"id":""},{}]}"#)
        var provider = ProviderConfig()
        provider.models = [ModelEntry(id: "preserved")]
        let original = provider.models

        #expect(await failure(from: client, provider: provider) == .emptyList)
        #expect(provider.models == original)
    }

    /// Sanitizes a transport error that contains a synthetic endpoint detail.
    @Test func testTransportFailureIsSanitized() async {
        let privateDetail = "https://private.example.test/path?synthetic=query"
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(
            chunks: [],
            terminalError: TransportError.connection(privateDetail)
        ))
        let error = await failure(from: ModelDiscovery(transport: transport), provider: ProviderConfig())
        #expect(error == .transport("connection-failed"))
        #expect(error?.localizedDescription.contains(privateDetail) == false)
    }

    /// Reassembles a multibyte identifier split at every byte boundary in the response.
    @Test func testChunkBoundaryReassembly() async throws {
        let body = #"{"data":[{"id":"model-雪","name":"split-雪"}]}"#
        let bytes = Data(body.utf8)
        let chunks = ScriptedTransport.chunks(bytes, splitAt: Array(1..<bytes.count))
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: chunks))
        let client = ModelDiscovery(transport: transport)
        let result = try await client.discover(provider: ProviderConfig())
        #expect(result.models.first?.id == "model-雪")
        #expect(result.models.first?.name == "split-雪")
    }

    /// Builds a one-chunk synthetic response at the requested status.
    private func makeClient(body: String, status: Int = 200) -> (ModelDiscovery, ScriptedTransport) {
        let bytes = Data(body.utf8)
        let chunks = ScriptedTransport.chunks(bytes, splitAt: [])
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(status: status, chunks: chunks))
        return (ModelDiscovery(transport: transport), transport)
    }

    /// Returns the sanitized discovery error produced by a scripted response, if any.
    private func failure(from client: ModelDiscovery, provider: ProviderConfig) async -> ModelDiscoveryError? {
        do {
            _ = try await client.discover(provider: provider)
            return nil
        } catch let error as ModelDiscoveryError {
            return error
        } catch {
            return nil
        }
    }
}
