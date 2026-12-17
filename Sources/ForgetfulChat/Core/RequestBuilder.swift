// RequestBuilder.swift — pure conversion of chat state and provider settings
// into immutable, bounded OpenAI-compatible request snapshots.
import Foundation

/// Actionable local failures raised before a request can be sent.
enum RequestBuildError: LocalizedError, Sendable {
    case missingProvider
    case missingModel
    case conflictingOutputLimits
    case bodyTooLarge(Int)
    case invalidSettings
    case emptyImagePrompt
    case contextBudgetExceeded(Int)
    case outputExceedsContext(Int)
    case outputExceedsReportedLimit(Int)

    /// Provides corrective text without exposing credentials or request content.
    var errorDescription: String? {
        switch self {
        case .missingProvider:
            "This chat's provider is no longer available. Choose a configured provider in Settings."
        case .missingModel:
            "The selected model is missing or no longer configured. Choose an available model."
        case .conflictingOutputLimits:
            "Both max_tokens and max_completion_tokens would be sent. Remove one output limit in provider or model settings."
        case .bodyTooLarge(let bytes):
            "The encoded request is \(bytes) bytes, above the 10 MiB limit. Shorten the text or remove attachments."
        case .invalidSettings:
            "Provider settings are invalid. Review the endpoint, headers, timeouts, model parameters and additional JSON."
        case .emptyImagePrompt:
            "Enter a non-empty image prompt before generating an image."
        case .contextBudgetExceeded(let limit):
            "Required instructions and conversation exceed the conservative context budget (\(limit) tokens). Increase Context window, reduce Generation token limit, or shorten the message."
        case .outputExceedsContext(let limit):
            "Generation token limit leaves no input room in the effective context window (\(limit) tokens). Lower Generation token limit or increase Context window."
        case .outputExceedsReportedLimit(let limit):
            "Generation token limit exceeds the provider-reported maximum (\(limit) tokens). Lower it in Settings → Providers."
        }
    }
}

/// Builds pure request snapshots from committed provider settings and RAM-only chat state.
public struct RequestBuilder: RequestBuilding {
    /// Creates the stateless request serializer used by the composition root.
    public init() {}
    /// Serializes eligible history, attachments and resolved parameters into a chat snapshot.
    public func buildChatRequest(chat: Chat, provider: ProviderConfig, settings: AppSettings) throws -> RequestSnapshot {
        guard let chatProviderID = chat.providerID,
              chatProviderID == provider.id,
              settings.providers.contains(where: { $0.id == provider.id && $0 == provider }) else {
            throw RequestBuildError.missingProvider
        }
        guard let modelID = chat.modelID, !modelID.isEmpty,
              let listedModel = provider.models.first(where: { $0.id == modelID }) else {
            throw RequestBuildError.missingModel
        }
        let model = effectiveModel(listedModel, in: provider)
        // Capability metadata is advisory; the provider decides whether its model accepts this request.
        try validateProvider(provider)

        let override = provider.modelOverrides[modelID]
        /// Encode each size directly from retained bytes, never materializing full-size data URLs first.
        func history(side: Int) throws -> [JSONValue] {
            var remaining = Limits.requestBodyMaxBytes
            var messages: [JSONValue] = []
            let scopedSystem = chat.systemOverride ?? provider.systemPrompt
            let system = [settings.globalSystemPrompt, scopedSystem].filter { !$0.isEmpty }.joined(separator: "\n\n")
            if !system.isEmpty {
                messages.append(message(role: "system", content: .string(system)))
            }

            // Preserve the most recent scored run as a trimmable exchange, without resending the
            // reference, candidates, private judge instructions or a full transcript of critiques.
            let latest = chat.messages.last { $0.similarityScore != nil }
            for chatMessage in chat.messages where chatMessage.state != .queued {
                if chatMessage.id == latest?.id, let batchID = chatMessage.referenceBatchID {
                    let scores = chat.messages.compactMap { candidate -> (Int, Double)? in
                        guard candidate.referenceBatchID == batchID, let number = candidate.referenceNumber,
                              let score = candidate.similarityScore else { return nil }
                        return (number, score)
                    }.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }
                    let results = scores.map { "#\($0.0)=\($0.1)" }.joined(separator: ", ")
                    if let original = chat.messages.first(where: { $0.role == .user && $0.referenceBatchID == batchID }) {
                        messages.append(message(role: "user", content: .string(original.answerText)))
                    }
                    messages.append(message(role: "assistant", content: .string("Image similarity_score out of 100, best first: " + results)))
                }
                guard chatMessage.imagePrompt == nil, !chatMessage.isImagePreparation else { continue }
                switch chatMessage.role {
                case .user:
                    guard chatMessage.state == .completed else { continue }
                    let userContent = try userContent(for: chatMessage, side: side, remaining: &remaining)
                    if let userContent {
                        messages.append(message(role: "user", content: userContent))
                    }
                case .assistant:
                    guard chatMessage.state == .completed, !chatMessage.answerText.isEmpty else { continue }
                    messages.append(message(role: "assistant", content: .string(chatMessage.answerText)))
                }
            }

            return messages
        }

        var parameters = try resolvedParameters(provider: provider, override: override)
        try provider.thinkingSettings(modelID: modelID).apply(to: &parameters)
        for name in override?.omittedParameterNames ?? [] { parameters.removeValue(forKey: name) }
        if parameters["max_tokens"] != nil && parameters["max_completion_tokens"] != nil {
            throw RequestBuildError.conflictingOutputLimits
        }

        let outputTokens = Self.outputTokens(in: parameters)
        if let reported = model.reportedMaxOutputTokens, let outputTokens, outputTokens > reported {
            throw RequestBuildError.outputExceedsReportedLimit(reported)
        }
        let configuredWindow = override?.contextWindowTokens ?? provider.parameters.contextWindowTokens
        let contextWindow = configuredWindow.map { min($0, model.reportedContextWindow ?? $0) } ?? model.reportedContextWindow
        var messages: [JSONValue] = []
        let hasPhotos = chat.messages.contains { !$0.photos.isEmpty && !$0.isImagePreparation }
        for side in [768, 512, 320, 192, 96] {
            do {
                let attempt = try history(side: side)
                if let contextWindow {
                    messages = try boundedContext(attempt, window: contextWindow, outputTokens: outputTokens ?? 0,
                        imageActions: provider.imageActionMode != .disabled)
                } else {
                    messages = attempt
                }
                break
            } catch RequestBuildError.contextBudgetExceeded where side > 96 && hasPhotos {
                continue
            } catch RequestBuildError.bodyTooLarge where side > 96 && hasPhotos {
                continue
            }
        }

        var body: [String: JSONValue] = [
            "model": .string(modelID),
            "stream": .bool(true),
            "n": .number(1),
            "messages": .array(messages)
        ]
        body.merge(parameters) { _, new in new }
        let encoded = try encode(body)
        guard encoded.count <= Limits.requestBodyMaxBytes else {
            throw RequestBuildError.bodyTooLarge(encoded.count)
        }

        do {
            let baseURL = try resolveBase(provider.baseURL)
            _ = try resolveOperation(base: baseURL, relative: provider.paths.chat)
            let headers = try mergedRequestHeaders(auth: provider.auth, custom: provider.customHeaders)
            return RequestSnapshot(
                id: UUID(),
                chatID: chat.id,
                opToken: UUID(),
                providerID: provider.id,
                modelID: modelID,
                baseURL: baseURL,
                operationPath: provider.paths.chat,
                headers: headers,
                body: body,
                thoughtProfile: override?.thoughtProfile ?? provider.thoughtProfile,
                timeouts: RequestSnapshot.Timeouts(
                    firstByte: Double(provider.firstByteTimeoutSeconds),
                    idle: Double(provider.idleTimeoutSeconds),
                    total: Double(provider.chatTotalTimeoutSeconds)
                ),
                createdAt: Date(), providerConfiguration: provider, operationKind: .chat
            )
        } catch {
            throw RequestBuildError.invalidSettings
        }
    }

    /// Reads the final wire output limit after typed settings, model overrides, extra JSON and omissions resolve.
    private static func outputTokens(in parameters: [String: JSONValue]) -> Int? {
        for key in ["max_completion_tokens", "max_tokens"] {
            if case .number(let number)? = parameters[key], let value = Int(exactly: number) { return value }
        }
        return nil
    }

    /// Keeps system instructions and the latest user exchange, dropping only oldest complete exchanges to fit a conservative budget.
    /// Encoded UTF-8 bytes are an intentionally conservative token proxy, not a provider tokenizer. A fixed allowance covers tool schema injection.
    private func boundedContext(_ messages: [JSONValue], window: Int, outputTokens: Int, imageActions: Bool) throws -> [JSONValue] {
        guard outputTokens < window else { throw RequestBuildError.outputExceedsContext(window) }
        let available = window - outputTokens
        let system = messages.filter { Self.role(of: $0) == "system" }
        var exchanges: [[JSONValue]] = []
        for message in messages where Self.role(of: message) != "system" {
            if Self.role(of: message) == "user" || exchanges.isEmpty { exchanges.append([message]) }
            else { exchanges[exchanges.count - 1].append(message) }
        }
        let latestUser = exchanges.indices.last { index in exchanges[index].contains { Self.role(of: $0) == "user" } }
        var total = 32 + (imageActions ? 4096 : 0)
        let systemCost = try contextCost(system)
        let exchangeCosts = try exchanges.map(contextCost)
        for cost in [systemCost] + exchangeCosts {
            let sum = total.addingReportingOverflow(cost)
            guard !sum.overflow else { throw RequestBuildError.contextBudgetExceeded(window) }
            total = sum.partialValue
        }
        var omitted = Set<Int>()
        for index in exchanges.indices where total > available && index != latestUser {
            let roles = Set(exchanges[index].map(Self.role(of:)))
            // A user whose response stopped or failed stays context; never silently split a completed exchange.
            guard roles.contains("user"), roles.contains("assistant") else { continue }
            omitted.insert(index)
            total -= exchangeCosts[index]
        }
        guard total <= available else { throw RequestBuildError.contextBudgetExceeded(window) }
        return system + exchanges.indices.filter { !omitted.contains($0) }.flatMap { exchanges[$0] }
    }

    /// Adds bounded wire/role overhead without constructing a duplicate whole-conversation serialization on every trim step.
    private func contextCost(_ messages: [JSONValue]) throws -> Int {
        var total = 0
        for message in messages {
            let next = try total.addingReportingOverflow(VisionBudget.cost(message))
            guard !next.overflow else { throw RequestBuildError.bodyTooLarge(Limits.requestBodyMaxBytes + 1) }
            total = next.partialValue
        }
        return total
    }

    /// Reads a role from app-built wire messages; malformed external content is never promoted to a role.
    private static func role(of message: JSONValue) -> String {
        guard case .object(let fields) = message, case .string(let role)? = fields["role"] else { return "" }
        return role
    }

    /// Builds a prompt-only image request with JSON Accept and optional image parameters.
    public func buildImageRequest(
        chatID: UUID,
        prompt: String,
        size: String?,
        imageProvider: ImageProviderConfig,
        settings: AppSettings
    ) throws -> RequestSnapshot {
        guard settings.allImageProviders.contains(imageProvider) else { throw RequestBuildError.missingProvider }
        guard imageProvider.apiFormat != .openAI || !imageProvider.modelID.isEmpty else { throw RequestBuildError.missingModel }
        guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw RequestBuildError.emptyImagePrompt
        }
        guard ConfigValidator.validateImageProvider(imageProvider).isEmpty else {
            throw RequestBuildError.invalidSettings
        }
        let resolutionPolicy = ImageResolutionPolicy(provider: imageProvider)
        let resolvedSize = size ?? imageProvider.defaultSize
        guard resolutionPolicy.allows(resolvedSize, format: imageProvider.apiFormat) else {
            throw RequestBuildError.invalidSettings
        }

        var body: [String: JSONValue]
        if imageProvider.apiFormat == .stableDiffusion {
            body = ["prompt": .string(prompt), "steps": .number(25),
                    "batch_size": .number(1), "n_iter": .number(1),
                    "send_images": .bool(true), "save_images": .bool(false),
                    "do_not_save_samples": .bool(true), "do_not_save_grid": .bool(true)]
        } else if imageProvider.apiFormat == .mflux {
            body = ["prompt": .string(prompt), "stream": .bool(false)]
        } else {
            body = ["model": .string(imageProvider.modelID), "prompt": .string(prompt), "n": .number(1)]
            if let responseFormat = imageProvider.responseFormat.requestValue {
                body["response_format"] = .string(responseFormat)
            }
        }
        body.merge(try extraObject(imageProvider.extraJSON, image: true)) { _, new in new }
        // Serialize the effective values shown by the chat, including native defaults, without guessing generic capabilities.
        let controls = imageProvider.resolvedGenerationControls
        if let key = controls.guidanceKey, let value = imageProvider.guidanceValue { body[key] = .number(value) }
        if let key = controls.stepsKey, let value = imageProvider.samplingStepsValue { body[key] = .number(Double(value)) }
        try Self.applyImageResolution(resolvedSize, format: imageProvider.apiFormat, to: &body)
        // Each explicit image attempt gets a fresh seed after extra-parameter precedence is resolved.
        body = ImageGenerationSeed.shared.refreshing(body, format: imageProvider.apiFormat)
        let encoded = try encode(body)
        guard encoded.count <= Limits.requestBodyMaxBytes else {
            throw RequestBuildError.bodyTooLarge(encoded.count)
        }

        do {
            let baseURL = try resolveBase(imageProvider.baseURL)
            _ = try resolveOperation(base: baseURL, relative: imageProvider.imagePath)
            var headers = try mergedRequestHeaders(auth: imageProvider.auth, custom: imageProvider.customHeaders)
            headers = headers.filter { $0.key.caseInsensitiveCompare("Accept") != .orderedSame }
            headers["Accept"] = "application/json"
            return RequestSnapshot(
                id: UUID(),
                chatID: chatID,
                opToken: UUID(),
                providerID: imageProvider.id,
                modelID: imageProvider.modelID,
                baseURL: baseURL,
                operationPath: imageProvider.imagePath,
                headers: headers,
                body: body,
                thoughtProfile: .default,
                timeouts: RequestSnapshot.Timeouts(
                    firstByte: Double(imageProvider.firstByteTimeoutSeconds),
                    idle: Double(imageProvider.idleTimeoutSeconds),
                    total: Double(imageProvider.totalTimeoutSeconds)
                ),
                createdAt: Date(), operationKind: .image, imageAPIFormat: imageProvider.apiFormat,
                imageResolutionPolicy: resolutionPolicy
            )
        } catch {
            throw RequestBuildError.invalidSettings
        }
    }

    /// Applies the configured/requested size after extra JSON so the explicit resolution always controls output geometry.
    private static func applyImageResolution(_ resolution: String?, format: ImageAPIFormat,
                                             to body: inout [String: JSONValue]) throws {
        body.removeValue(forKey: "size")
        body.removeValue(forKey: "width")
        body.removeValue(forKey: "height")
        guard let resolution else { return }
        guard let dimensions = ImageDimensions(resolution) else { throw RequestBuildError.invalidSettings }
        if format == .stableDiffusion {
            guard let stableDiffusionDimensions = StableDiffusionParameters.dimensions(dimensions.wireValue) else {
                throw RequestBuildError.invalidSettings
            }
            body["width"] = .number(Double(stableDiffusionDimensions.width))
            body["height"] = .number(Double(stableDiffusionDimensions.height))
        } else if format == .mflux {
            body["width"] = .number(Double(dimensions.width))
            body["height"] = .number(Double(dimensions.height))
        } else {
            body["size"] = .string(dimensions.wireValue)
        }
    }

    /// Checks the complete provider draft so invalid selected settings fail locally.
    private func validateProvider(_ provider: ProviderConfig) throws {
        guard ConfigValidator.validateProvider(provider).isEmpty else {
            throw RequestBuildError.invalidSettings
        }
    }

    /// Resolves typed defaults, model overrides and decoded extra JSON in precedence order.
    private func resolvedParameters(provider: ProviderConfig, override: ModelOverride?) throws -> [String: JSONValue] {
        var values: [String: JSONValue] = [:]
        values["temperature"] = .number(provider.parameters.temperature ?? 1)
        if let topP = provider.parameters.topP { values["top_p"] = .number(topP) }
        var outputName = provider.parameters.outputLimitName
        var outputValue = provider.parameters.outputLimitValue
        if let seed = provider.parameters.seed { values["seed"] = .number(Double(seed)) }
        var stop = provider.parameters.stop

        if let override {
            if let temperature = override.temperature { values["temperature"] = .number(temperature) }
            if let topP = override.topP { values["top_p"] = .number(topP) }
            if let name = override.outputLimitName { outputName = name }
            if let value = override.outputLimitValue { outputValue = value }
            if let seed = override.seed { values["seed"] = .number(Double(seed)) }
            if let overrideStop = override.stop { stop = overrideStop }
        }
        if let outputName, let outputValue {
            values[outputName.rawValue] = .number(Double(outputValue))
        } else if outputName != nil || outputValue != nil {
            throw RequestBuildError.invalidSettings
        }
        if !stop.isEmpty { values["stop"] = .array(stop.map(JSONValue.string)) }

        values.merge(try extraObject(provider.parameters.extraJSON, image: false)) { _, new in new }
        if let override, !override.extraJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            values.merge(try extraObject(override.extraJSON, image: false)) { _, new in new }
        }
        return values
    }

    /// Decodes optional JSON objects and converts configuration errors to a safe local failure.
    private func extraObject(_ raw: String, image: Bool) throws -> [String: JSONValue] {
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [:] }
        guard ConfigValidator.extraJSONProblem(raw, image: image) == nil else {
            throw RequestBuildError.invalidSettings
        }
        do {
            guard let object = try JsonHelpers.decodeObjectLimiting(
                raw,
                maxBytes: Limits.extraJSONMaxBytes,
                maxDepth: Limits.extraJSONMaxDepth
            ) else { throw RequestBuildError.invalidSettings }
            return object
        } catch {
            throw RequestBuildError.invalidSettings
        }
    }

    /// Encodes a body with the canonical JSON helper for request construction and preflight validation.
    func encode(_ body: [String: JSONValue]) throws -> Data {
        do { return try JsonHelpers.data(from: .object(body)) }
        catch { throw RequestBuildError.invalidSettings }
    }

    /// Converts a user turn into plain text or text-plus-image content parts.
    /// Text files and locally extracted PDF text join the user message; images use image_url data URLs.
    /// Base64 is transport encoding, not text understanding: generic binary blocks need provider/model support.
    /// Provider-native file uploads/IDs are a different API and are intentionally not created by this serializer.
    private func userContent(for message: Message, side: Int, remaining: inout Int) throws -> JSONValue? {
        var textParts: [String] = []
        if !message.answerText.isEmpty { textParts.append(message.answerText) }
        let images: [(Data, String)] = message.attachments.compactMap { attachment in
            if case .image(_, let bytes, let mime) = attachment.kind { return (bytes, mime) }
            return nil
        }
        for attachment in message.attachments {
            switch attachment.kind {
            case .image:
                continue
            case .text(let fileName, let text, let truncated):
                let basename = Self.basename(fileName)
                let fence = Self.fence(for: text)
                var block = "File: \(basename)\n\(fence)\n\(text)\n\(fence)"
                if truncated { block += "\n[Text truncated at the configured attachment limit.]" }
                textParts.append(block)
            case .binary(let fileName, let base64):
                textParts.append("File: \(Self.basename(fileName))\n```base64\n\(base64)\n```")
            case .note(let fileName, let sizeBytes):
                textParts.append("File: \(Self.basename(fileName)) (\(sizeBytes) bytes; too large to include)")
            }
        }
        let combinedText = textParts.joined(separator: "\n\n")
        guard !images.isEmpty else {
            return combinedText.isEmpty ? nil : .string(combinedText)
        }
        var parts: [JSONValue] = []
        if !combinedText.isEmpty {
            parts.append(.object(["type": .string("text"), "text": .string(combinedText)]))
        }
        for (source, type) in images {
            let (bytes, mime) = try VisionBudget.compact(source, mime: type, side: side)
            let cost = ((bytes.count + 2) / 3) * 4 + mime.utf8.count + 13
            guard cost <= remaining else { throw RequestBuildError.bodyTooLarge(Limits.requestBodyMaxBytes + 1) }
            remaining -= cost
            let url = "data:\(mime);base64,\(bytes.base64EncodedString())"
            parts.append(.object([
                "type": .string("image_url"),
                "image_url": .object(["url": .string(url)])
            ]))
        }
        return .array(parts)
    }

    /// Creates one wire-format role/content message.
    private func message(role: String, content: JSONValue) -> JSONValue {
        .object(["role": .string(role), "content": content])
    }

    /// Selects a basename without retaining directory segments from an attachment name.
    private static func basename(_ fileName: String) -> String {
        fileName.components(separatedBy: CharacterSet(charactersIn: "/\\")).last ?? fileName
    }

    /// Chooses a backtick fence longer than every run in the enclosed content.
    private static func fence(for content: String) -> String {
        var longest = 0
        var current = 0
        for scalar in content.unicodeScalars {
            if scalar == "`" {
                current += 1
                longest = max(longest, current)
            } else {
                current = 0
            }
        }
        return String(repeating: "`", count: max(3, longest + 1))
    }
}
