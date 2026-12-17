// RequestStatistics.swift — content-free RAM-only observations for the compact chat status bar.
import Foundation

/// Captures one admitted attempt's timing, output size and available request limits without retaining its payload.
public struct RequestStatistics: Sendable {
    public var state: String
    public internal(set) var startedUptime: TimeInterval
    public var finishedUptime: TimeInterval?
    public var firstOutputUptime: TimeInterval?
    public var outputCharacters = 0
    public let contextEstimate: Int?
    public let contextWindow: Int?
    public let outputLimit: Int?

    /// Reads only numeric metadata from the immutable request; elapsed time includes time since its captured submission.
    init(snapshot: RequestSnapshot, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        state = snapshot.operationKind == .image ? "Generating" : "Waiting"
        startedUptime = now - max(0, Date().timeIntervalSince(snapshot.createdAt))
        if case .array(let messages)? = snapshot.body["messages"], let costs = try? messages.map(VisionBudget.cost) {
            contextEstimate = costs.reduce(32, +) + (snapshot.providerConfiguration?.imageActionMode == .disabled ? 0 : 4096)
        } else { contextEstimate = nil }
        if let provider = snapshot.providerConfiguration,
           let model = provider.models.first(where: { $0.id == snapshot.modelID }) {
            let override = provider.modelOverrides[model.id]
            let configured = override?.contextWindowTokens ?? provider.parameters.contextWindowTokens
            contextWindow = configured.map { min($0, model.reportedContextWindow ?? $0) } ?? model.reportedContextWindow
        } else { contextWindow = nil }
        var output: Int?
        for key in ["max_tokens", "max_completion_tokens"] {
            if case .number(let value)? = snapshot.body[key] { output = Int(exactly: value) }
        }
        outputLimit = output
    }

    /// Returns a frozen final duration or the monotonic running elapsed time.
    public func elapsed(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> TimeInterval {
        max(0, (finishedUptime ?? now) - startedUptime)
    }

    /// Reports measured streamed characters per second; this is deliberately not labelled tokens per second.
    public func charactersPerSecond(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Double? {
        guard let firstOutputUptime, outputCharacters > 0 else { return nil }
        let duration = (finishedUptime ?? now) - firstOutputUptime
        guard duration > 0.05 else { return nil }
        return Double(outputCharacters) / duration
    }

    /// Estimates token throughput using a declared characters-per-token heuristic, never provider-measured usage.
    /// Four characters per token is a rough text approximation; language, code and the selected tokenizer can differ substantially.
    public func estimatedTokensPerSecond(averageCharactersPerToken: Double = 4,
                                        at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Double? {
        guard averageCharactersPerToken.isFinite, averageCharactersPerToken > 0,
              let speed = charactersPerSecond(at: now) else { return nil }
        return speed / averageCharactersPerToken
    }

    /// Freezes the last observed attempt with a visible terminal outcome.
    mutating func finish(_ state: String) {
        self.state = state
        finishedUptime = ProcessInfo.processInfo.systemUptime
    }
}
