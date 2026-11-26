// CompletionSound.swift — short, quiet, RAM-only task-completion tone with no recording or staging files.
import AppKit
import Foundation

/// Owns one synthesized sound, keeping playback independent of provider speech and microphone permissions.
@MainActor
final class CompletionSound {
    static let shared = CompletionSound()
    private let sound: NSSound?

    /// Builds a 100 ms mono PCM tone with a smooth envelope to avoid abrupt clicks.
    private init() {
        let rate = 22050
        let count = rate / 10
        let payloadBytes = count * 2
        var wav = Data()
        /// Appends a little-endian RIFF integer without depending on machine byte order.
        func appendInteger(_ value: UInt32, bytes: Int) {
            for index in 0..<bytes { wav.append(UInt8((value >> (8 * index)) & 255)) }
        }
        wav.append(contentsOf: "RIFF".utf8)
        appendInteger(UInt32(36 + payloadBytes), bytes: 4)
        wav.append(contentsOf: "WAVEfmt ".utf8)
        appendInteger(16, bytes: 4)
        appendInteger(1, bytes: 2)
        appendInteger(1, bytes: 2)
        appendInteger(UInt32(rate), bytes: 4)
        appendInteger(UInt32(rate * 2), bytes: 4)
        appendInteger(2, bytes: 2)
        appendInteger(16, bytes: 2)
        wav.append(contentsOf: "data".utf8)
        appendInteger(UInt32(payloadBytes), bytes: 4)
        for sample in 0..<count {
            let position = Double(sample) / Double(count - 1)
            let envelope = pow(sin(.pi * position), 2)
            let value = Int16(6000 * envelope * sin(2 * .pi * 880 * Double(sample) / Double(rate)))
            appendInteger(UInt32(UInt16(bitPattern: value)), bytes: 2)
        }
        sound = NSSound(data: wav)
        sound?.volume = 0.5
    }

    /// Exposes parsed tone duration for validating the RAM-only sound asset without playing it.
    var duration: TimeInterval? { sound?.duration }

    /// Plays once without interrupting an already playing completion tone or creating a notification record.
    func play() {
        guard let sound, !sound.isPlaying else { return }
        sound.currentTime = 0
        sound.play()
    }
}
