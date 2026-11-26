// LocalProviderCompatibilityTests.swift — gated production transport probe for the private loopback provider.
import Foundation
import Testing
@testable import ForgetfulChat

/// Runs exactly one deterministic local chat completion only when explicitly enabled.
struct LocalProviderCompatibilityTests {
    /// Sends a production URLSession request and records the exact coordinator terminal outcome and timing.
    @Test @MainActor func testSingleGatedProductionChatCompletion() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["FC_RUN_LOCAL_PROVIDER_TESTS"] == "1" else { return }
        guard let token = environment["FC_LOCAL_BEARER_TOKEN"], !token.isEmpty,
              let resultPath = environment["FC_LOCAL_PROVIDER_RESULT_FILE"] else {
            Issue.record("The enabled provider probe is missing a required private runner input.")
            return
        }

        let startedAt = Date()
        let monotonicStart = ProcessInfo.processInfo.systemUptime
        let snapshot = RequestSnapshot(
            id: UUID(), chatID: UUID(), opToken: UUID(), providerID: UUID(),
            modelID: "Qwen3.8-27B-U-MLX-8bit:no-mtp",
            baseURL: URL(string: "http://127.0.0.1:1235/v1")!,
            operationPath: "chat/completions",
            headers: [
                "Content-Type": "application/json",
                "Accept": "text/event-stream",
                "Authorization": "Bearer \(token)"
            ],
            body: [
                "model": .string("Qwen3.8-27B-U-MLX-8bit:no-mtp"),
                "stream": .bool(true),
                "n": .number(1),
                "temperature": .number(0),
                "messages": .array([
                    .object(["role": .string("user"), "content": .string("Reply with exactly: PONG")])
                ])
            ],
            thoughtProfile: .default,
            timeouts: .init(firstByte: 300, idle: 120, total: 300),
            createdAt: startedAt
        )
        let handle = OperationHandle(
            opToken: snapshot.opToken, generation: 0, chatID: snapshot.chatID,
            kind: .chat, snapshotID: snapshot.id, targetMessageID: UUID(), snapshot: snapshot
        )
        let observer = LocalProviderOperationObserver()
        let coordinator = RequestCoordinator(transport: EphemeralStreamTransport(), assetTransfer: nil)
        coordinator.start(handle: handle, observer: observer)

        let hardDeadline = monotonicStart + 310
        while observer.outcomes.isEmpty && ProcessInfo.processInfo.systemUptime < hardDeadline {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        if observer.outcomes.isEmpty {
            coordinator.cancel(chatID: snapshot.chatID)
            let cancellationDeadline = ProcessInfo.processInfo.systemUptime + 1
            while observer.outcomes.isEmpty && ProcessInfo.processInfo.systemUptime < cancellationDeadline {
                try await Task.sleep(nanoseconds: 50_000_000)
            }
        }
        let endedAt = Date()
        let normalizedText = Self.redactPrivate(observer.answerText, token: token)
        let outcome = Self.normalizedOutcome(observer.outcomes.first, text: observer.answerText)
        let record: [String: Any] = [
            "target": "http://127.0.0.1:1235/v1/chat/completions",
            "model": "Qwen3.8-27B-U-MLX-8bit:no-mtp",
            "prompt": "Reply with exactly: PONG",
            "stream": true,
            "started_at": ISO8601DateFormatter().string(from: startedAt),
            "ended_at": ISO8601DateFormatter().string(from: endedAt),
            "duration_seconds": ProcessInfo.processInfo.systemUptime - monotonicStart,
            "terminal_state": outcome.state,
            "reason": outcome.reason,
            "classification": outcome.classification,
            "response": normalizedText,
            "response_matches_expected": observer.answerText.trimmingCharacters(in: .whitespacesAndNewlines) == "PONG"
        ]
        do {
            let data = try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: URL(fileURLWithPath: resultPath), options: .atomic)
        } catch {
            Issue.record("The provider probe could not persist its normalized result.")
        }
    }

    /// Removes the private token and user-specific path/name fragments from captured model text.
    private static func redactPrivate(_ text: String, token: String) -> String {
        var safe = text.replacingOccurrences(of: token, with: "<redacted>")
        if !NSHomeDirectory().isEmpty { safe = safe.replacingOccurrences(of: NSHomeDirectory(), with: "<host-home>") }
        if let user = ProcessInfo.processInfo.environment["USER"], !user.isEmpty {
            safe = safe.replacingOccurrences(of: user, with: "<host-user>")
        }
        safe = safe.replacingOccurrences(of: "SergeyFM", with: "<host-user>")
        return safe
    }

    /// Reduces app terminal results to secret-free state and reason fields.
    private static func normalizedOutcome(
        _ outcome: OperationOutcome?,
        text: String
    ) -> (state: String, reason: String, classification: String) {
        guard let outcome else {
            return ("no-terminal-observed", "outer-hard-deadline-expired", "environment-or-product-unresolved")
        }
        switch outcome {
        case .completed(let finishReason):
            let expected = text.trimmingCharacters(in: .whitespacesAndNewlines) == "PONG"
            return ("completed", finishReason, expected && finishReason == "stop" ? "compatible" : "provider-response-mismatch")
        case .completedImage:
            return ("completed-image", "unexpected-image-terminal", "product-or-provider-contract-mismatch")
        case .stopped:
            return ("stopped", "coordinator-stopped", "environment-or-product-unresolved")
        case .failed(let notice):
            switch notice.kind {
            case .http(let status, _):
                return ("failed", "http-status-\(status)", "provider-environment")
            case .transport(let category):
                return ("failed", "transport-\(category)", "transport-or-environment")
            case .timeout(let kind):
                let reason: String
                switch kind {
                case .firstByte: reason = "first-byte-timeout"
                case .idle: reason = "idle-timeout"
                case .total: reason = "total-timeout"
                }
                return ("failed", reason, "provider-queue-or-environment")
            }
        }
    }
}

/// Collects one operation's answer and terminal result without exposing diagnostics.
@MainActor
private final class LocalProviderOperationObserver: OperationObserver {
    private(set) var outcomes: [OperationOutcome] = []
    private(set) var answerFragments: [String] = []

    /// Records the provider's accepted-stream transition.
    func didBeginStreaming(handle: OperationHandle) {}

    /// Retains answer deltas in provider delivery order.
    func didAppend(handle: OperationHandle, thought: String?, answer: String?) {
        if let answer, !answer.isEmpty { answerFragments.append(answer) }
    }

    /// Captures the operation's terminal state.
    func didFinish(handle: OperationHandle, outcome: OperationOutcome) { outcomes.append(outcome) }

    /// Joins streamed answer fragments exactly once for the normalized record.
    var answerText: String { answerFragments.joined() }
}
