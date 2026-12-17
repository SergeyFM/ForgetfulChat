// MemoryBudget.swift — shared session accounting for retained payloads and operation peaks.
// The actor-facing API serializes asynchronous operations; its small locked ledger also lets
// MainActor chat commits update the same total synchronously without waiting behind a request.
import Foundation

/// Payload category used to select the maximum legal size of one bounded reservation.
enum MemoryReservationKind: Sendable, Hashable {
    case attachment
    case chatResponse
    case image
    case fileDownload
    case operationPeak
    case requestBuild
    /// Audio capture, playback and provider transient buffers, with a dedicated admission ceiling.
    case audioOperation
}

/// Errors returned when a proposed reservation violates a category cap or the shared session limit.
public enum BudgetError: Error, Sendable, Equatable {
    /// The proposed byte count is not positive.
    case invalidReservation
    /// One reservation exceeds its category-specific cap.
    case overReservation
    /// The reservation or retained payload would exceed the shared session budget.
    case overBudget
}

/// Opaque identity for one accepted budget reservation; callers release it on every terminal path.
public struct Reservation: Sendable, Hashable {
    fileprivate let id: UUID
    fileprivate let kind: MemoryReservationKind
    fileprivate let bytes: Int64
}

/// Thread-safe ledger shared by the actor and synchronous MainActor content commits.
/// It counts payload bytes and declared operation peaks, not allocator overhead or exact process RSS.
private final class MemoryBudgetLedger: @unchecked Sendable {
    private let lock = NSLock()
    private var maximumBytes = Int64(Limits.sessionPayloadBudgetBytes)
    private var retainedPayloadBytes: Int64 = 0

    /// Reads the current configured allowance under the same lock as reservations.
    var limitBytes: Int64 {
        lock.lock(); defer { lock.unlock() }
        return maximumBytes
    }

    /// Changes the allowance without discarding retained content or invalidating active reservations.
    func setLimit(_ bytes: Int64) {
        guard (64 * 1024 * 1024...16384 * 1024 * 1024).contains(bytes) else { return }
        lock.lock(); defer { lock.unlock() }
        maximumBytes = bytes
    }
    private var activeReservationBytes: Int64 = 0
    private var reservations: [UUID: Reservation] = [:]

    /// Returns the total of active-operation reservations under the ledger lock.
    var reservedBytes: Int64 {
        lock.lock()
        defer { lock.unlock() }
        return activeReservationBytes
    }

    /// Returns the retained session payload estimate under the ledger lock.
    var retainedBytes: Int64 {
        lock.lock()
        defer { lock.unlock() }
        return retainedPayloadBytes
    }

    /// Returns retained payload plus active operation peaks under the ledger lock.
    var usedBytes: Int64 {
        lock.lock()
        defer { lock.unlock() }
        return retainedPayloadBytes + activeReservationBytes
    }

    /// Updates the store's conservative retained-payload estimate if the combined budget still fits.
    func replaceRetainedBytes(with bytes: Int64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard bytes >= 0 else { return false }
        let (total, overflow) = bytes.addingReportingOverflow(activeReservationBytes)
        guard !overflow, total <= maximumBytes || bytes <= retainedPayloadBytes else { return false }
        retainedPayloadBytes = bytes
        return true
    }

    /// Applies one retained-payload delta if the new aggregate remains inside the session limit.
    func adjustRetainedBytes(by delta: Int64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let (nextRetained, retainedOverflow) = retainedPayloadBytes.addingReportingOverflow(delta)
        guard !retainedOverflow, nextRetained >= 0 else { return false }
        let (total, totalOverflow) = nextRetained.addingReportingOverflow(activeReservationBytes)
        guard !totalOverflow, total <= maximumBytes || delta <= 0 else { return false }
        retainedPayloadBytes = nextRetained
        return true
    }

    /// Admits one bounded operation reservation without racing retained-payload updates.
    func reserve(kind: MemoryReservationKind, bytes: Int64) throws -> Reservation {
        lock.lock()
        defer { lock.unlock() }
        guard bytes > 0 else { throw BudgetError.invalidReservation }
        guard bytes <= Self.cap(for: kind) else { throw BudgetError.overReservation }
        let (newReserved, reservedOverflow) = activeReservationBytes.addingReportingOverflow(bytes)
        let (total, totalOverflow) = retainedPayloadBytes.addingReportingOverflow(newReserved)
        guard !reservedOverflow, !totalOverflow, total <= maximumBytes else {
            throw BudgetError.overBudget
        }
        let reservation = Reservation(id: UUID(), kind: kind, bytes: bytes)
        reservations[reservation.id] = reservation
        activeReservationBytes = newReserved
        return reservation
    }

    /// Resizes a matching token atomically; failed growth retains the old token and accounting.
    func resize(_ reservation: Reservation, to bytes: Int64, expectedKind: MemoryReservationKind, allowGrowth: Bool) throws -> Reservation {
        lock.lock()
        defer { lock.unlock() }
        guard let stored = reservations[reservation.id], stored == reservation, stored.kind == expectedKind else {
            throw BudgetError.invalidReservation
        }
        guard bytes > 0 else { throw BudgetError.invalidReservation }
        guard bytes <= Self.cap(for: stored.kind), allowGrowth || bytes <= stored.bytes else {
            throw BudgetError.overReservation
        }
        let delta = bytes - stored.bytes
        let (nextReserved, overflow) = activeReservationBytes.addingReportingOverflow(delta)
        let (total, totalOverflow) = retainedPayloadBytes.addingReportingOverflow(nextReserved)
        guard !overflow, !totalOverflow, total <= maximumBytes || delta <= 0 else { throw BudgetError.overBudget }
        let resized = Reservation(id: stored.id, kind: stored.kind, bytes: bytes)
        reservations[stored.id] = resized
        activeReservationBytes = nextReserved
        return resized
    }

    /// Releases a matching reservation once; unknown, modified or repeated tokens do not change totals.
    func release(_ reservation: Reservation) {
        lock.lock()
        defer { lock.unlock() }
        guard let stored = reservations[reservation.id], stored == reservation else { return }
        reservations.removeValue(forKey: reservation.id)
        activeReservationBytes = max(0, activeReservationBytes - stored.bytes)
    }

    /// Returns the maximum legal size for one reservation category.
    private static func cap(for kind: MemoryReservationKind) -> Int64 {
        switch kind {
        case .attachment: Int64(Limits.totalAttachmentBytes)
        case .chatResponse: Int64(Limits.chatSSEBodyMaxBytes)
        case .image: Int64(Limits.perAssetMaxBytes)
        case .fileDownload: Int64(Limits.perAssetMaxBytes)
        case .operationPeak: Int64.max
        case .requestBuild: Int64(4 * Limits.requestBodyMaxBytes)
        case .audioOperation: Int64(AudioLimits.operationPeakMaxBytes)
        }
    }
}

/// Session-wide accounting for retained chat payloads and active transport/decode peaks.
/// Retained estimates are updated synchronously by the store; async reservations are actor-safe.
public actor MemoryBudget {
    private nonisolated let ledger = MemoryBudgetLedger()

    /// Configured shared session allowance; this is not the process resident-memory measurement.
    public nonisolated var limitBytes: Int64 { ledger.limitBytes }

    /// Applies a validated settings allowance; lowering it blocks growth while allowing existing content to be released.
    public nonisolated func setLimit(bytes: Int64) { ledger.setLimit(bytes) }

    /// Creates an empty session-wide payload account.
    public init() {}

    /// Returns bytes currently held for in-flight operation peaks, excluding retained chat state.
    public var reservedBytes: Int64 { ledger.reservedBytes }

    /// Returns the current retained payload estimate, excluding active operation peaks.
    public var retainedBytes: Int64 { ledger.retainedBytes }

    /// Returns retained payload plus active operation reservations.
    public var usedBytes: Int64 { ledger.usedBytes }

    /// Replaces the retained payload estimate if it fits alongside all active reservations.
    /// The store calls this before committing growth and after removing content.
    @discardableResult
    nonisolated func replaceRetainedPayloadBytes(_ bytes: Int64) -> Bool {
        ledger.replaceRetainedBytes(with: bytes)
    }

    /// Applies a synchronous retained-payload delta for one store mutation.
    @discardableResult
    nonisolated func adjustRetainedPayloadBytes(by delta: Int64) -> Bool {
        ledger.adjustRetainedBytes(by: delta)
    }

    /// Reserves the encoded request ceiling while a store builds a new captured request snapshot.
    nonisolated func reserveRequestBuildPeak(vision: Bool = false) throws -> Reservation {
        // Allow for bounded data URLs, thumbnail work, JSON encoding and transient serialization copies.
        try ledger.reserve(kind: .requestBuild, bytes: Int64((vision ? 4 : 1) * Limits.requestBodyMaxBytes))
    }

    /// Releases a synchronous request-build reservation after its temporary encoding work has ended.
    nonisolated func releaseRequestBuildPeak(_ reservation: Reservation) {
        ledger.release(reservation)
    }

    /// Reserves positive bytes subject to the category cap and aggregate session budget.
    func reserve(kind: MemoryReservationKind, bytes: Int64) throws -> Reservation {
        try ledger.reserve(kind: kind, bytes: bytes)
    }

    /// Reserves a conservative peak that may combine request, response and decode buffers.
    func reserveOperationPeak(bytes: Int64) throws -> Reservation {
        try ledger.reserve(kind: .operationPeak, bytes: bytes)
    }

    /// Atomically shrinks an active operation peak after decode-only temporary buffers have been released.
    func shrinkOperationPeak(_ reservation: Reservation, to bytes: Int64) throws -> Reservation {
        try ledger.resize(reservation, to: bytes, expectedKind: .operationPeak, allowGrowth: false)
    }

    /// Reserves a bounded external file-card download for the explicit Save flow.
    public func reserveFileDownload(bytes: Int64) throws -> Reservation {
        guard bytes > 0 else { throw BudgetError.invalidReservation }
        guard bytes <= Int64(Limits.fileCardDownloadMaxBytes) else { throw BudgetError.overReservation }
        return try ledger.reserve(kind: .fileDownload, bytes: bytes)
    }

    /// Reserves inline Save materialization bytes against the shared session ceiling.
    public func reserveSaveMaterialization(bytes: Int64) throws -> Reservation {
        guard bytes > 0 else { throw BudgetError.invalidReservation }
        return try ledger.reserve(kind: .operationPeak, bytes: bytes)
    }

    /// Reserves audio capture, playback or provider buffers within the audio-specific 96 MiB ceiling.
    public func reserveAudioOperation(bytes: Int64) throws -> Reservation {
        guard bytes > 0 else { throw BudgetError.invalidReservation }
        guard bytes <= Int64(AudioLimits.operationPeakMaxBytes) else { throw BudgetError.overReservation }
        return try ledger.reserve(kind: .audioOperation, bytes: bytes)
    }

    /// Changes an audio lease between encoded-transfer and playback phases without releasing its retained bytes.
    public func resizeAudioOperation(_ reservation: Reservation, to bytes: Int64) throws -> Reservation {
        try ledger.resize(reservation, to: bytes, expectedKind: .audioOperation, allowGrowth: true)
    }

    /// Releases a matching reservation once; repeated releases are harmless.
    public func release(_ reservation: Reservation) {
        ledger.release(reservation)
    }
}
