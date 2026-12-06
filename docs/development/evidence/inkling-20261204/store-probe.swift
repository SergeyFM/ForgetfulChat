// Temporary synthetic investigation driver for the production chat store and transport.
import Foundation
import Testing
@testable import ForgetfulChat

/// Runs explicitly invoked synthetic real-provider checks without loading user configuration.
@Suite(.serialized) @MainActor
struct InklingInvestigationProbeTests {
    /// Exercises reasoning followed by Off in one retained multi-turn app conversation per model.
    @Test func liveMultiTurn() async throws {
        guard ProcessInfo.processInfo.environment["FC_INKLING_PROBE"] == "1" else { return }
        var records: [[String: Any]] = []
        for model in ["Inkling-2-Mini-U-MLX", "Inkling-2-Mini-U-MLX-mtp"] {
            var provider = ProviderConfig(baseURL: "http://127.0.0.1:1235/v1")
            provider.models = [ModelEntry(id: model)]
            provider.selectedModelID = model
            provider.parameters.temperature = 0
            provider.parameters.outputLimitName = .maxTokens
            provider.parameters.outputLimitValue = 1024
            provider.firstByteTimeoutSeconds = 120
            provider.idleTimeoutSeconds = 60
            provider.chatTotalTimeoutSeconds = 1800
            provider.parameters.thinking = ThinkingSettings(format: .reasoningEffort, levels: [.off, .high], level: .high)
            var settings = AppSettings.initial
            settings.providers = [provider]
            settings.defaultChatProviderID = provider.id
            let coordinator = RequestCoordinator(transport: EphemeralStreamTransport(), assetTransfer: nil)
            let store = ChatsStore(requestBuilding: RequestBuilder(), settingsProvider: { settings }, engine: coordinator)
            let chatID = store.newChat()
            let expectedAnswers = ProcessInfo.processInfo.environment["FC_INKLING_LONG"] == "1" ? ["221", "203", "221", "221"] : ["221", "203", "221"]
            for (turn, expected) in expectedAnswers.enumerated() {
                if turn > 0 {
                    settings.providers[0].parameters.thinking?.level = .off
                    if turn == 2 {
                        settings.providers[0].parameters.thinking = nil
                        settings.providers[0].parameters.extraJSON = #"{"reasoning_effort":"0"}"#
                    }
                }
                let shortPrompt = expected == "221" ? "What is 13 times 17? Answer with only the integer." : "What is 7 times 29? Answer with only the integer."
                let prompt = turn == 3 ? String(repeating: "Synthetic app prefill: amber birch cedar delta ember frost green harbor.\n", count: 6000) + shortPrompt : shortPrompt
                let began = ProcessInfo.processInfo.systemUptime
                store.updateDraft(chatID: chatID) { $0.text = prompt }
                let submission = store.send(chatID: chatID)
                try #require(submission == .started)
                let until = ProcessInfo.processInfo.systemUptime + 1800
                while store.activeOperationCount > 0 && ProcessInfo.processInfo.systemUptime < until {
                    try await Task.sleep(nanoseconds: 100_000_000)
                }
                let chat = try #require(store.chats.first)
                let message = try #require(chat.messages.last)
                #expect(message.answerText.trimmingCharacters(in: .whitespacesAndNewlines) == expected)
                guard case .completed = message.state else { print("PROBE FAILURE", message.error as Any, message.requestSnapshot?.timeouts as Any); Issue.record("Expected completed answer"); return }
                let snapshot = try #require(message.requestSnapshot)
                #expect(snapshot.body["reasoning_effort"] == .string(turn == 0 ? "high" : turn == 1 ? "none" : "0"))
                let wire = try RequestBuilder().encode(snapshot.body)
                for earlier in chat.messages.dropLast() where !earlier.thoughtText.isEmpty {
                    #expect(!String(decoding: wire, as: UTF8.self).contains(earlier.thoughtText))
                }
                records.append(["model": model, "turn": turn + 1, "effort": turn == 0 ? "high" : turn == 1 ? "none" : "0",
                    "answer": message.answerText, "thought_chars": message.thoughtText.count, "completed": true, "seconds": ProcessInfo.processInfo.systemUptime - began, "prompt_chars": prompt.count])
            }
        }
        try JSONSerialization.data(withJSONObject: records, options: [.prettyPrinted, .sortedKeys])
            .write(to: URL(fileURLWithPath: ProcessInfo.processInfo.environment["FC_INKLING_LONG"] == "1" ? "/tmp/forgetfulchat-inkling-probe/store-long-results.json" : "/tmp/forgetfulchat-inkling-probe/store-results.json"))
    }
}
