// ModelDiscovery.swift — bounded, explicit provider model-list discovery.
// It owns one provider-configured GET and parses metadata into pure merge results;
// callers decide whether to commit a successful result to provider settings.
import CoreFoundation
import Foundation

/// Safe, actionable discovery failures that never include response bodies or request details.
public enum ModelDiscoveryError: Error, LocalizedError, Equatable, Sendable {
    case http(Int)
    case bodyTooLarge
    case invalidListPath
    case notJSON
    case emptyList
    case transport(String)

    /// Describes the failure using only a status or a stable generic category.
    public var errorDescription: String? {
        switch self {
        case .http(let status): "Model discovery failed with HTTP status \(status)."
        case .bodyTooLarge: "The provider model list exceeded the response size limit."
        case .invalidListPath: "The provider model-list path must be `data` or `$`."
        case .notJSON: "The provider model list was not valid JSON."
        case .emptyList: "The provider response did not contain a model list."
        case .transport(let category): "Model discovery failed (\(category))."
        }
    }
}

/// Successful discovery output; selection is retained while availability is reported separately.
public struct ModelDiscoveryResult: Sendable {
    public let models: [ModelEntry]
    public let selectedModelID: String?
    /// False when no selected ID exists or the selected ID is absent from the merged list.
    public let selectedModelPresent: Bool
}

/// Fetches model metadata over the provider's authenticated streaming transport.
public struct ModelDiscovery: Sendable {
    private let transport: any StreamTransport

    /// Creates a discovery client backed by the app's bounded stream transport.
    public init(transport: any StreamTransport) {
        self.transport = transport
    }

    /// Fetches and merges the configured provider's model list without mutating its settings.
    public func discover(provider: ProviderConfig) async throws -> ModelDiscoveryResult {
        guard provider.modelListPath == "data" || provider.modelListPath == "$" else {
            throw ModelDiscoveryError.invalidListPath
        }
        guard !Task.isCancelled else { throw ModelDiscoveryError.transport("cancelled") }

        let request: StreamRequest
        do {
            let base = try resolveBase(provider.baseURL)
            let url = try resolveOperation(base: base, relative: provider.paths.models)
            let headers = try mergedRequestHeaders(auth: provider.auth, custom: provider.customHeaders)
            request = StreamRequest(
                url: url,
                method: "GET",
                headers: headers,
                body: nil,
                firstByteTimeout: Double(provider.firstByteTimeoutSeconds),
                idleTimeout: Double(provider.idleTimeoutSeconds),
                totalTimeout: Double(provider.chatTotalTimeoutSeconds),
                maxBodyBytes: Limits.discoveryBodyMaxBytes,
                redirectPolicy: .sameOriginMax(3)
            )
        } catch {
            // Configuration errors may quote private endpoints or header values.
            throw ModelDiscoveryError.transport("invalid-request")
        }

        let handle = transport.start(request)
        let body = try await withTaskCancellationHandler {
            try await readResponse(from: handle)
        } onCancel: {
            handle.cancel()
        }
        let discovered = try Self.parse(body, listPath: provider.modelListPath)
        let merged = Self.merge(
            existing: provider.models,
            discovered: discovered,
            selectedModelID: provider.selectedModelID
        )
        let selectionPresent = provider.selectedModelID.map { selected in
            merged.contains(where: { $0.id == selected })
        } ?? false
        return ModelDiscoveryResult(
            models: merged,
            selectedModelID: provider.selectedModelID,
            selectedModelPresent: selectionPresent
        )
    }

    /// Combines old and newly discovered models by exact ID, keeping manual entries authoritative.
    /// The selected ID remains caller-owned; discovery reports its presence without changing it.
    static func merge(
        existing: [ModelEntry],
        discovered: [ModelEntry],
        selectedModelID _: String?
    ) -> [ModelEntry] {
        var latestByID: [String: ModelEntry] = [:]
        var discoveredOrder: [ModelEntry] = []
        for model in discovered where latestByID[model.id] == nil {
            let normalized = ModelEntry(
                id: model.id,
                name: model.name,
                chat: model.chat,
                vision: model.vision,
                imageGeneration: model.imageGeneration,
                isManual: false,
                reportedContextWindow: model.reportedContextWindow,
                reportedMaxOutputTokens: model.reportedMaxOutputTokens,
                reportedThinking: model.reportedThinking,
                reportedTemperature: model.reportedTemperature, reportedTopP: model.reportedTopP,
                supportedParameters: model.supportedParameters
            )
            latestByID[model.id] = normalized
            discoveredOrder.append(normalized)
        }

        // Reserve every manual ID first so an earlier discovered entry cannot shadow it.
        let manualIDs = Set(existing.lazy.filter(\.isManual).map(\.id))
        var result: [ModelEntry] = []
        var emittedDiscoveredIDs = Set<String>()
        for old in existing {
            if old.isManual {
                // User-entered identities/capabilities stay authoritative; live numeric capacity metadata is independent.
                var manual = old
                if let discovered = latestByID[old.id] {
                    manual.reportedContextWindow = discovered.reportedContextWindow
                    manual.reportedMaxOutputTokens = discovered.reportedMaxOutputTokens
                    manual.reportedThinking = discovered.reportedThinking
                    manual.reportedTemperature = discovered.reportedTemperature
                    manual.reportedTopP = discovered.reportedTopP
                    manual.supportedParameters = discovered.supportedParameters
                }
                result.append(manual)
            } else if !manualIDs.contains(old.id),
                      let replacement = latestByID[old.id],
                      emittedDiscoveredIDs.insert(old.id).inserted {
                // Existing discoveries keep their position but take current metadata.
                result.append(replacement)
            }
        }
        for model in discoveredOrder
        where !manualIDs.contains(model.id) && emittedDiscoveredIDs.insert(model.id).inserted {
            result.append(model)
        }
        return result
    }

    /// Reads one bounded response, stopping and cancelling on any early protocol failure.
    private func readResponse(from handle: any StreamHandle) async throws -> Data {
        var status: Int?
        var body = Data()
        do {
            for try await event in handle.events {
                try Task.checkCancellation()
                switch event {
                case .headers(let receivedStatus, _):
                    guard status == nil else {
                        handle.cancel()
                        throw ModelDiscoveryError.transport("invalid-response")
                    }
                    status = receivedStatus
                    guard (200...299).contains(receivedStatus) else {
                        handle.cancel()
                        throw ModelDiscoveryError.http(receivedStatus)
                    }
                case .bytes(let fragment):
                    guard status != nil else {
                        handle.cancel()
                        throw ModelDiscoveryError.transport("invalid-response")
                    }
                    let remaining = Limits.discoveryBodyMaxBytes - body.count
                    guard fragment.count <= remaining else {
                        handle.cancel()
                        throw ModelDiscoveryError.bodyTooLarge
                    }
                    body.append(fragment)
                case .eof:
                    guard status != nil else {
                        handle.cancel()
                        throw ModelDiscoveryError.transport("invalid-response")
                    }
                    return body
                }
            }
            throw ModelDiscoveryError.transport("invalid-response")
        } catch let error as ModelDiscoveryError {
            throw error
        } catch let error as TransportError {
            throw Self.mapTransportError(error)
        } catch is CancellationError {
            throw ModelDiscoveryError.transport("cancelled")
        } catch {
            throw ModelDiscoveryError.transport("request-failed")
        }
    }

    /// Converts transport failures to stable safe categories without exposing payloads.
    private static func mapTransportError(_ error: TransportError) -> ModelDiscoveryError {
        switch error {
        case .http(let status, _): .http(status)
        case .bodyTooLarge: .bodyTooLarge
        case .firstByteTimeout, .idleTimeout, .totalTimeout: .transport("timeout")
        case .connection: .transport("connection-failed")
        case .redirectRejected: .transport("redirect-rejected")
        case .cancelled: .transport("cancelled")
        }
    }

    /// Parses the selected list envelope, skipping invalid entries and deduplicating first-wins.
    private static func parse(_ body: Data, listPath: String) throws -> [ModelEntry] {
        guard listPath == "data" || listPath == "$" else { throw ModelDiscoveryError.invalidListPath }
        let document: Any
        do {
            document = try JSONSerialization.jsonObject(with: body, options: [.fragmentsAllowed])
        } catch {
            throw ModelDiscoveryError.notJSON
        }

        let rawEntries: [Any]
        if listPath == "$" {
            guard let array = document as? [Any] else { throw ModelDiscoveryError.emptyList }
            rawEntries = array
        } else {
            guard let object = document as? [String: Any],
                  let array = object["data"] as? [Any] else {
                throw ModelDiscoveryError.emptyList
            }
            rawEntries = array
        }
        guard !rawEntries.isEmpty else { throw ModelDiscoveryError.emptyList }

        var seenIDs = Set<String>()
        var models: [ModelEntry] = []
        for raw in rawEntries {
            guard let entry = raw as? [String: Any],
                  let id = entry["id"] as? String,
                  !id.isEmpty,
                  seenIDs.insert(id).inserted else { continue }
            let suppliedName = entry["name"] as? String
            let capabilities = entry["capabilities"] as? [String: Any]
            let type = entry["model_type"] as? String
            let architecture = entry["architecture"] as? [String: Any]
            let inputs = architecture?["input_modalities"] as? [String]
            let outputs = architecture?["output_modalities"] as? [String]
            let defaults = entry["default_parameters"] as? [String: Any] ?? [:]
            let topProvider = entry["top_provider"] as? [String: Any] ?? [:]
            let contexts = [Self.reportedLimit(entry, names: ["max_model_len", "context_length", "context_window", "max_context_length", "max_context_window"]),
                            Self.reportedLimit(topProvider, names: ["context_length"])].compactMap { $0 }
            let outputLimits = [Self.reportedLimit(entry, names: ["max_output_tokens", "max_completion_tokens"]),
                                Self.reportedLimit(topProvider, names: ["max_completion_tokens"])].compactMap { $0 }
            models.append(ModelEntry(
                id: id,
                name: suppliedName.flatMap { $0.isEmpty ? nil : $0 } ?? id,
                chat: Self.capability(capabilities?["chat"], fallback: ["llm", "vlm"].contains(type ?? "") ? .supported : ["embedding", "reranker", "audio_tts", "audio_stt"].contains(type ?? "") ? .unsupported : .unknown),
                vision: Self.capability(capabilities?["vision"], fallback: inputs.map { $0.contains("image") ? .supported : .unsupported } ?? (type == "vlm" ? .supported : type == "llm" ? .unsupported : .unknown)),
                imageGeneration: Self.capability(
                    capabilities?["imageGeneration"] ?? capabilities?["image_generation"],
                    fallback: outputs.map { $0.contains("image") ? .supported : .unsupported } ?? .unknown
                ),
                reportedContextWindow: contexts.min(),
                reportedMaxOutputTokens: outputLimits.min(),
                reportedThinking: Self.reportedThinking(entry),
                reportedTemperature: Self.reportedProbability(defaults["temperature"], range: 0...2),
                reportedTopP: Self.reportedProbability(defaults["top_p"], range: 0...1),
                supportedParameters: Self.parameterNames(entry["supported_parameters"])
            ))
        }
        guard !models.isEmpty else { throw ModelDiscoveryError.emptyList }
        return models
    }

    /// Accepts explicit optional API extensions only; a plain OpenAI/oMLX model listing supplies no inferred thinking list.
    private static func reportedThinking(_ entry: [String: Any]) -> ThinkingSettings? {
        if let object = entry["thinking"] as? [String: Any], JSONSerialization.isValidJSONObject(object),
           let bytes = try? JSONSerialization.data(withJSONObject: object),
           var metadata = try? JSONDecoder().decode(ThinkingSettings.self, from: bytes),
           metadata.format != .automatic, metadata.format != .unsupported, metadata.validationIssues.isEmpty {
            metadata.level = nil
            return metadata
        }
        guard let names = entry["reasoning_effort_levels"] as? [String], !names.isEmpty, names.count <= 32 else { return nil }
        let levels = names.map { ThinkingLevel(rawValue: $0 == "none" ? "off" : $0) }
        let rawDefault = entry["default_reasoning_effort"] as? String
        let defaultLevel = rawDefault.map { ThinkingLevel(rawValue: $0 == "none" ? "off" : $0) }
        let format: ThinkingFormat
        if let raw = entry["thinking_format"] {
            guard let name = raw as? String, let parsed = ThinkingFormat(rawValue: name) else { return nil }
            format = parsed
        } else { format = .reasoningEffort }
        let value = ThinkingSettings(format: format, levels: levels, defaultLevel: defaultLevel)
        guard format != .automatic, format != .unsupported, value.validationIssues.isEmpty else { return nil }
        return value
    }

    /// Reads finite sampling defaults without confusing booleans, nulls or provider defaults with capability limits.
    private static func reportedProbability(_ raw: Any?, range: ClosedRange<Double>) -> Double? {
        guard let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              number.doubleValue.isFinite, range.contains(number.doubleValue) else { return nil }
        return number.doubleValue
    }

    /// Preserves a bounded unique list of advertised wire parameter names; no thinking-level list is inferred from it.
    private static func parameterNames(_ raw: Any?) -> [String]? {
        guard let names = raw as? [String], names.count <= 64,
              names.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 80 && $0.unicodeScalars.allSatisfy { CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_").contains($0) } }) else { return nil }
        var seen = Set<String>()
        return names.filter { seen.insert($0).inserted }
    }

    /// Accepts only finite explicit positive integer capacities, never booleans, strings, defaults or inferred model-name values.
    private static func reportedLimit(_ entry: [String: Any], names: [String]) -> Int? {
        names.compactMap { name -> Int? in
            guard let number = entry[name] as? NSNumber,
                  CFGetTypeID(number) != CFBooleanGetTypeID(),
                  let value = Int(exactly: number.doubleValue), TokenBudgetLimits.isValid(value) else { return nil }
            return value
        }.min()
    }

    /// Maps only explicit capability metadata; absent or unrecognized values remain unknown.
    private static func capability(_ value: Any?, fallback: Capability = .unknown) -> Capability {
        guard let value else { return fallback }
        if let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() {
            return number.boolValue ? .supported : .unsupported
        }
        if let label = value as? String, let capability = Capability(rawValue: label) {
            return capability
        }
        return fallback
    }
}
