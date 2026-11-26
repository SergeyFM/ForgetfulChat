// ProviderConnectionTest.swift — explicit synthetic provider smoke request with no transcript side effects.
// Billable chat/image tests run only after explicit user actions through the bounded coordinator.
import Foundation

/// Result of an explicitly requested provider connection check without returning response content.
public enum ProviderConnectionTestResult: Sendable, Equatable {
    /// The configured model accepted and completed the synthetic request.
    case succeeded
    /// A bounded, sanitized failure suitable for the Settings test control.
    case failed(String)
    /// The user canceled the test before it completed.
    case cancelled
}

/// Redacted operation endpoint and bounded synthetic JSON shown before an explicit billable test.
public struct ProviderConnectionPreview: Sendable, Equatable {
    /// Resolved path with no credential or query component.
    public let url: String
    /// Synthetic request payload with secret-like parameter values replaced.
    public let payload: String
}

/// Runs one bounded synthetic completion through the production coordinator and keeps no transcript copy.
@MainActor
public final class ProviderConnectionTest {
    private let coordinator: RequestCoordinator

    /// Shares the app's request coordinator so provider-test traffic uses the same transport and memory limits.
    public init(coordinator: RequestCoordinator) {
        self.coordinator = coordinator
    }

    /// Validates only the selected chat profile so unrelated unfinished draft profiles do not block its test.
    public static func validationIssues(provider: ProviderConfig, settings: AppSettings) -> [String] {
        guard settings.schemaVersion == AppSettings.defaultSchemaVersion else {
            return ["The saved settings version is unsupported. Repair or reset settings before testing."]
        }
        guard settings.providers.contains(provider) else { return ["Select an available provider before testing."] }
        var issues = ConfigValidator.validateProvider(provider)
        if let modelID = provider.selectedModelID,
           let model = provider.models.first(where: { $0.id == modelID }) {
            if effectiveModel(model, in: provider).chat == .unsupported {
                issues.append("Choose a chat-capable model before testing this provider.")
            }
        } else { issues.append("Select a configured model before testing this provider.") }
        return issues
    }

    /// Validates the selected image profile across primary and additional profiles without replacing it.
    public static func imageValidationIssues(provider: ImageProviderConfig, settings: AppSettings) -> [String] {
        guard settings.schemaVersion == AppSettings.defaultSchemaVersion else {
            return ["The saved settings version is unsupported. Repair or reset settings before testing."]
        }
        guard settings.allImageProviders.contains(provider) else { return ["Select an available image provider before testing."] }
        return ConfigValidator.validateImageProvider(provider)
    }

    /// Builds a no-network chat preview from synthetic content, never from a live conversation.
    public func preview(provider: ProviderConfig, settings: AppSettings) -> ProviderConnectionPreview? {
        guard Self.validationIssues(provider: provider, settings: settings).isEmpty,
              let modelID = provider.selectedModelID else { return nil }
        let message = Message(
            id: UUID(), role: .user, parts: [.answer("Reply with exactly OK.")], state: .completed,
            imagePrompt: nil, requestSnapshot: nil, attachments: []
        )
        let chat = Chat(
            id: UUID(), title: "Connection preview", manuallyNamed: true,
            providerID: provider.id, modelID: modelID, systemOverride: nil,
            messages: [message], draft: ComposerState(text: "", attachments: [], rejections: [])
        )
        guard let snapshot = try? RequestBuilder().buildChatRequest(chat: chat, provider: provider, settings: settings),
              let url = try? resolveOperation(base: snapshot.baseURL, relative: snapshot.operationPath),
              let value = Self.jsonValue(snapshot.body),
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]),
              let payload = String(data: data, encoding: .utf8) else { return nil }
        return ProviderConnectionPreview(url: url.absoluteString, payload: Self.boundedPreview(payload))
    }

    /// Builds a no-network image request preview using only the fixed synthetic test prompt.
    public func previewImageProvider(_ provider: ImageProviderConfig, settings: AppSettings) -> ProviderConnectionPreview? {
        guard Self.imageValidationIssues(provider: provider, settings: settings).isEmpty,
              let snapshot = try? RequestBuilder().buildImageRequest(
                chatID: UUID(), prompt: "A simple blue circle on a white background.",
                size: provider.defaultSize, imageProvider: provider, settings: settings
              ),
              let url = try? resolveOperation(base: snapshot.baseURL, relative: snapshot.operationPath),
              let value = Self.jsonValue(snapshot.body),
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]),
              let payload = String(data: data, encoding: .utf8) else { return nil }
        return ProviderConnectionPreview(url: url.absoluteString, payload: Self.boundedPreview(payload))
    }

    /// Sends a synthetic “reply with OK” request only when called by an explicit Settings action.
    public func run(provider: ProviderConfig, settings: AppSettings) async -> ProviderConnectionTestResult {
        let issues = Self.validationIssues(provider: provider, settings: settings)
        guard issues.isEmpty else { return .failed(issues.joined(separator: "\n")) }
        guard let modelID = provider.selectedModelID,
              provider.models.contains(where: { $0.id == modelID }) else {
            return .failed("Select a configured model before testing this provider.")
        }

        let chatID = UUID()
        let userMessage = Message(
            id: UUID(), role: .user, parts: [.answer("Reply with exactly OK.")], state: .completed,
            imagePrompt: nil, requestSnapshot: nil, attachments: []
        )
        let chat = Chat(
            id: chatID, title: "Connection test", manuallyNamed: true,
            providerID: provider.id, modelID: modelID, systemOverride: nil,
            messages: [userMessage], draft: ComposerState(text: "", attachments: [], rejections: [])
        )
        let snapshot: RequestSnapshot
        do {
            snapshot = try RequestBuilder().buildChatRequest(chat: chat, provider: provider, settings: settings)
        } catch {
            return .failed("The provider settings could not build a valid test request.")
        }

        return await execute(snapshot)
    }

    /// Sends a user-approved synthetic image request and discards returned bytes after validation.
    public func runImageProvider(_ provider: ImageProviderConfig, settings: AppSettings) async -> ProviderConnectionTestResult {
        let issues = Self.imageValidationIssues(provider: provider, settings: settings)
        guard issues.isEmpty else { return .failed(issues.joined(separator: "\n")) }
        let snapshot: RequestSnapshot
        do {
            snapshot = try RequestBuilder().buildImageRequest(
                chatID: UUID(), prompt: "A simple blue circle on a white background.",
                size: provider.defaultSize, imageProvider: provider, settings: settings
            )
        } catch {
            return .failed("The image provider settings could not build a valid test request.")
        }

        return await execute(snapshot)
    }

    /// Owns one coordinator operation until its terminal callback or user cancellation.
    private func execute(_ snapshot: RequestSnapshot) async -> ProviderConnectionTestResult {
        let chatID = snapshot.chatID
        return await withTaskCancellationHandler {
            guard !Task.isCancelled else { return .cancelled }
            return await withCheckedContinuation { continuation in
                let observer = ConnectionTestObserver(continuation: continuation)
                let handle = OperationHandle(
                    opToken: snapshot.opToken, generation: 0, chatID: chatID, kind: snapshot.operationKind,
                    snapshotID: snapshot.id, targetMessageID: UUID(), snapshot: snapshot
                )
                coordinator.start(handle: handle, observer: observer)
            }
        } onCancel: {
            Task { @MainActor [coordinator] in coordinator.cancel(chatID: chatID) }
        }
    }

    /// Converts captured request parameters to Foundation JSON while hiding likely credential fields.
    private static func jsonValue(_ value: [String: JSONValue]) -> [String: Any]? {
        redactedObject(value)
    }

    /// Recursively redacts secret-like extra parameter values without changing the actual request snapshot.
    private static func redact(_ value: JSONValue, key: String?) -> Any {
        if let key, isSecretKey(key) { return "[redacted]" }
        return switch value {
        case .string(let string): string
        case .number(let number): number
        case .bool(let bool): bool
        case .null: NSNull()
        case .array(let values): values.map { redact($0, key: nil) }
        case .object(let object): redactedObject(object)
        }
    }

    /// Converts an object while retaining each key for secret-name matching.
    private static func redactedObject(_ object: [String: JSONValue]) -> [String: Any] {
        Dictionary(uniqueKeysWithValues: object.map { ($0.key, redact($0.value, key: $0.key)) })
    }

    /// Recognizes credential-like JSON keys for display without applying heuristic filtering to request execution.
    private static func isSecretKey(_ key: String) -> Bool {
        let normalized = String(key.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
        return normalized == "auth" ||
            ["authorization", "cookie", "password", "passphrase", "secret", "token", "apikey", "accesskey", "privatekey", "credential"].contains { normalized.contains($0) }
    }

    /// Caps UI preview text so large configured JSON cannot create a giant Settings view.
    private static func boundedPreview(_ value: String) -> String {
        value.count <= 4_000 ? value : String(value.prefix(4_000)) + "\n… preview truncated …"
    }
}

/// Reduces all operation callbacks to one terminal success/failure without retaining response fragments.
@MainActor
private final class ConnectionTestObserver: OperationObserver {
    private var continuation: CheckedContinuation<ProviderConnectionTestResult, Never>?

    /// Owns the single result continuation for this synthetic request.
    init(continuation: CheckedContinuation<ProviderConnectionTestResult, Never>) {
        self.continuation = continuation
    }

    /// Ignores stream start because the user-facing outcome is terminal completion only.
    func didBeginStreaming(handle: OperationHandle) {}

    /// Discards synthetic response fragments instead of copying provider content into UI state.
    func didAppend(handle: OperationHandle, thought: String?, answer: String?) {}

    /// Resolves the test exactly once using a generic message for unexpected terminal states.
    func didFinish(handle: OperationHandle, outcome: OperationOutcome) {
        guard let continuation else { return }
        self.continuation = nil
        switch outcome {
        case .completed:
            continuation.resume(returning: .succeeded)
        case .stopped:
            continuation.resume(returning: .cancelled)
        case .failed(let notice):
            continuation.resume(returning: .failed(notice.message))
        case .completedImage:
            continuation.resume(returning: .succeeded)
        }
    }
}
