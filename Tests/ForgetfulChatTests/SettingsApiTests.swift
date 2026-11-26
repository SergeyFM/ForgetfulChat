// SettingsApiTests.swift — synthetic HTTP coverage for provider model discovery and admission cleanup.
import Foundation
import Testing
@testable import ForgetfulChat

/// Exercises public discovery behavior and the coordinator's shared-memory reservation seam.
@Suite(.serialized)
@MainActor
struct SettingsApiTests {
    /// Parses the standard data envelope and preserves selected-model availability.
    @Test func testDataEnvelopeDiscovery() async throws {
        var provider = Self.provider()
        provider.selectedModelID = "fixture-model"
        let host = Self.install(body: Data(#"{"data":[{"id":"fixture-model","name":"Fixture Model"}]}"#.utf8), for: provider)
        let discovery = ModelDiscovery(transport: Self.transport())

        let result = try await discovery.discover(provider: provider)

        #expect(result.models.map(\.id) == ["fixture-model"])
        #expect(result.models.first?.name == "Fixture Model")
        #expect(result.selectedModelPresent)
        #expect(SettingsDiscoveryURLProtocolRegistry.requestCount(for: host) == 1)
    }

    /// Parses the bare-array response shape selected by the `$` list path.
    @Test func testBareArrayDiscovery() async throws {
        var provider = Self.provider()
        provider.modelListPath = "$"
        let host = Self.install(body: Data(#"[{"id":"bare-model"}]"#.utf8), for: provider)
        let discovery = ModelDiscovery(transport: Self.transport())

        let result = try await discovery.discover(provider: provider)

        #expect(result.models.map(\.id) == ["bare-model"])
        #expect(SettingsDiscoveryURLProtocolRegistry.requestCount(for: host) == 1)
    }

    /// Rejects an unsupported list path before transport and keeps the diagnostic free of input text.
    @Test func testInvalidListPathIsSanitizedAndPrevalidated() async {
        var provider = Self.provider()
        provider.modelListPath = "private-path-fragment"
        let host = Self.install(body: Data(#"{"data":[{"id":"unused"}]}"#.utf8), for: provider)
        let discovery = ModelDiscovery(transport: Self.transport())

        do {
            _ = try await discovery.discover(provider: provider)
            Issue.record("Expected the invalid model-list path to fail")
        } catch let error as ModelDiscoveryError {
            Self.expectSanitized(error, equals: .invalidListPath, excluding: ["private-path-fragment"])
        } catch {
            Issue.record("Expected a sanitized ModelDiscoveryError")
        }

        #expect(SettingsDiscoveryURLProtocolRegistry.requestCount(for: host) == 0)
    }

    /// Maps malformed response bytes to a stable error without echoing the raw body.
    @Test func testNotJSONErrorIsSanitized() async {
        let secretFragment = "synthetic-raw-body-fragment"
        let provider = Self.provider()
        let host = Self.install(body: Data(secretFragment.utf8), for: provider)
        let discovery = ModelDiscovery(transport: Self.transport())

        do {
            _ = try await discovery.discover(provider: provider)
            Issue.record("Expected malformed JSON to fail")
        } catch let error as ModelDiscoveryError {
            Self.expectSanitized(error, equals: .notJSON, excluding: [secretFragment])
        } catch {
            Issue.record("Expected a sanitized ModelDiscoveryError")
        }

        #expect(SettingsDiscoveryURLProtocolRegistry.requestCount(for: host) == 1)
    }

    /// Maps an empty model array to a stable error without including response content.
    @Test func testEmptyListErrorIsSanitized() async {
        let secretFragment = "synthetic-empty-list-fragment"
        let provider = Self.provider()
        let host = Self.install(body: Data("{\"data\":[],\"marker\":\"\(secretFragment)\"}".utf8), for: provider)
        let discovery = ModelDiscovery(transport: Self.transport())

        do {
            _ = try await discovery.discover(provider: provider)
            Issue.record("Expected an empty model list to fail")
        } catch let error as ModelDiscoveryError {
            Self.expectSanitized(error, equals: .emptyList, excluding: [secretFragment])
        } catch {
            Issue.record("Expected a sanitized ModelDiscoveryError")
        }

        #expect(SettingsDiscoveryURLProtocolRegistry.requestCount(for: host) == 1)
    }

    /// Enforces the production discovery body cap and ensures oversized bytes are not exposed.
    @Test func testBodyTooLargeErrorIsSanitized() async {
        let secretFragment = "synthetic-oversize-body-fragment"
        var body = Data(secretFragment.utf8)
        body.append(Data(repeating: 0x78, count: Limits.discoveryBodyMaxBytes + 1 - body.count))
        let provider = Self.provider()
        let host = Self.install(body: body, for: provider)
        let discovery = ModelDiscovery(transport: Self.transport())

        do {
            _ = try await discovery.discover(provider: provider)
            Issue.record("Expected an oversized model-list response to fail")
        } catch let error as ModelDiscoveryError {
            Self.expectSanitized(error, equals: .bodyTooLarge, excluding: [secretFragment])
        } catch {
            Issue.record("Expected a sanitized ModelDiscoveryError")
        }

        #expect(SettingsDiscoveryURLProtocolRegistry.requestCount(for: host) == 1)
    }

    /// Releases the coordinator's discovery reservation after a successful model read.
    @Test func testCoordinatorReleasesBudgetAfterSuccess() async throws {
        let provider = Self.provider()
        let host = Self.install(body: Data(#"{"data":[{"id":"budget-success"}]}"#.utf8), for: provider)
        let budget = MemoryBudget()
        let coordinator = RequestCoordinator(transport: Self.transport(), assetTransfer: nil, budget: budget)

        let result = try await coordinator.discoverModels(provider: provider)

        #expect(result.models.map(\.id) == ["budget-success"])
        #expect(await budget.reservedBytes == 0)
        #expect(SettingsDiscoveryURLProtocolRegistry.requestCount(for: host) == 1)
    }

    /// Releases the coordinator's discovery reservation after response parsing fails.
    @Test func testCoordinatorReleasesBudgetAfterFailure() async {
        let provider = Self.provider()
        let host = Self.install(body: Data("synthetic-invalid-json".utf8), for: provider)
        let budget = MemoryBudget()
        let coordinator = RequestCoordinator(transport: Self.transport(), assetTransfer: nil, budget: budget)

        do {
            _ = try await coordinator.discoverModels(provider: provider)
            Issue.record("Expected model discovery to fail")
        } catch let error as ModelDiscoveryError {
            #expect(error == .notJSON)
        } catch {
            Issue.record("Expected ModelDiscoveryError")
        }

        #expect(await budget.reservedBytes == 0)
        #expect(SettingsDiscoveryURLProtocolRegistry.requestCount(for: host) == 1)
    }

    /// Cancels before coordinator admission and verifies no request or budget reservation is created.
    @Test func testCoordinatorCancellationBeforeAdmissionLeavesBudgetEmpty() async {
        let provider = Self.provider()
        let host = Self.install(body: Data(#"{"data":[{"id":"unused"}]}"#.utf8), for: provider)
        let budget = MemoryBudget()
        let coordinator = RequestCoordinator(transport: Self.transport(), assetTransfer: nil, budget: budget)
        let task = Task { try await coordinator.discoverModels(provider: provider) }
        task.cancel()

        do {
            _ = try await task.value
            Issue.record("Expected pre-admission cancellation")
        } catch is CancellationError {
            // Cancellation before reservation must leave no budget token to release.
        } catch {
            Issue.record("Expected CancellationError before discovery admission")
        }

        #expect(await budget.reservedBytes == 0)
        #expect(SettingsDiscoveryURLProtocolRegistry.requestCount(for: host) == 0)
    }

    /// Creates a provider with a unique synthetic HTTPS origin for one intercepted test request.
    private static func provider() -> ProviderConfig {
        let host = "settings-api-\(UUID().uuidString.lowercased()).example.invalid"
        return ProviderConfig(name: "Synthetic provider", baseURL: "https://\(host)/v1")
    }

    /// Installs one mock response and returns its synthetic host for request-count assertions.
    private static func install(body: Data, status: Int = 200, for provider: ProviderConfig) -> String {
        let host = URL(string: provider.baseURL)!.host!
        SettingsDiscoveryURLProtocolRegistry.install(.init(status: status, body: body), for: host)
        return host
    }

    /// Creates the production stream transport with only the scripted URL protocol installed.
    private static func transport() -> EphemeralStreamTransport {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SettingsDiscoveryURLProtocol.self]
        return EphemeralStreamTransport(configuration: configuration)
    }

    /// Checks the typed failure and confirms its localized description omits every supplied fragment.
    private static func expectSanitized(
        _ actual: ModelDiscoveryError,
        equals expected: ModelDiscoveryError,
        excluding fragments: [String]
    ) {
        #expect(actual == expected)
        let description = actual.localizedDescription
        for fragment in fragments {
            #expect(!description.contains(fragment))
        }
    }
}

/// Holds one synthetic HTTP response script delivered by the private URL protocol.
private struct SettingsDiscoveryResponse: Sendable {
    let status: Int
    let body: Data
}

/// Serializes one-shot response scripts and per-host request counts for the mock transport.
private enum SettingsDiscoveryURLProtocolRegistry {
    private static let lock = NSLock()
    private static var responses: [String: SettingsDiscoveryResponse] = [:]
    private static var requestCounts: [String: Int] = [:]

    /// Registers a response and resets its request count for a unique test host.
    static func install(_ response: SettingsDiscoveryResponse, for host: String) {
        lock.lock(); defer { lock.unlock() }
        responses[host] = response
        requestCounts[host] = 0
    }

    /// Records one intercepted request and consumes the host's canned response.
    static func claim(for host: String) -> SettingsDiscoveryResponse? {
        lock.lock(); defer { lock.unlock() }
        requestCounts[host, default: 0] += 1
        return responses.removeValue(forKey: host)
    }

    /// Returns how many requests reached the intercepted protocol for a synthetic host.
    static func requestCount(for host: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        return requestCounts[host, default: 0]
    }
}

/// Serves synthetic HTTPS model-list responses in process without opening sockets.
private final class SettingsDiscoveryURLProtocol: URLProtocol, @unchecked Sendable {
    /// Intercepts every request made by the test-only URLSession configuration.
    override class func canInit(with request: URLRequest) -> Bool { true }

    /// Returns the original request because synthetic responses have no cache identity.
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    /// Delivers the host's canned status and body or fails locally when no script exists.
    override func startLoading() {
        guard let url = request.url,
              let host = url.host,
              let script = SettingsDiscoveryURLProtocolRegistry.claim(for: host),
              let response = HTTPURLResponse(
                url: url,
                statusCode: script.status,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
              ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.resourceUnavailable))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !script.body.isEmpty { client?.urlProtocol(self, didLoad: script.body) }
        client?.urlProtocolDidFinishLoading(self)
    }

    /// Performs no asynchronous work, so URLSession cancellation requires no fixture cleanup.
    override func stopLoading() {}
}
