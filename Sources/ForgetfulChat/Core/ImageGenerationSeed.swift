// ImageGenerationSeed.swift — session-only seed allocation for explicitly requested image attempts.
import Foundation

/// Allocates distinct consecutive seeds in the nonnegative signed-32-bit range without persisting state.
/// The lock protects the sequence when UI tests or provider tests build requests on different threads.
final class ImageGenerationSeed: @unchecked Sendable {
    static let shared = ImageGenerationSeed()
    private let lock = NSLock()
    private var value = Int.random(in: 0...Int(Int32.max))

    /// Keeps seed allocation on one process-wide, lock-protected sequence.
    private init() {}

    /// Supplies a fresh native-SD seed, or refreshes an explicitly configured compatible-image seed.
    /// Standard OpenAI image bodies without a seed never gain an unsupported wire parameter.
    func refreshing(_ body: [String: JSONValue], format: ImageAPIFormat) -> [String: JSONValue] {
        guard format == .stableDiffusion || body["seed"] != nil else { return body }
        var updated = body
        updated["seed"] = .number(Double(next(excluding: body["seed"])))
        return updated
    }

    /// Advances a bounded sequence and skips the captured seed so each explicit replay changes it.
    private func next(excluding previous: JSONValue?) -> Int {
        lock.lock()
        defer { lock.unlock() }
        var result = value
        advance()
        if previous == .number(Double(result)) {
            result = value
            advance()
        }
        return result
    }

    /// Wraps deliberately at the provider-safe range boundary instead of overflowing an integer.
    private func advance() {
        value = value == Int(Int32.max) ? 0 : value + 1
    }
}
