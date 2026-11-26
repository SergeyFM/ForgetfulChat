// MemoryBudgetTests.swift — focused accounting, per-kind boundary and actor-serialization checks.
import Foundation
import Testing
@testable import ForgetfulChat

/// Verifies reservation accounting and concurrent admission without allocating payload buffers.
struct MemoryBudgetTests {
    /// Checks that accepted bytes are accounted exactly and release is idempotent.
    @Test func testReserveReleaseAndDoubleRelease() async throws {
        let budget = MemoryBudget()
        let first = try await budget.reserve(kind: .image, bytes: 1_024)
        let second = try await budget.reserve(kind: .chatResponse, bytes: 4_096)
        #expect(await budget.reservedBytes == 5_120)
        await budget.release(first)
        #expect(await budget.reservedBytes == 4_096)
        await budget.release(first)
        #expect(await budget.reservedBytes == 4_096)
        await budget.release(second)
        #expect(await budget.reservedBytes == 0)
    }

    /// Returns the typed budget error from one asynchronous reservation attempt, if any.
    private func reservationError(_ budget: MemoryBudget, kind: MemoryReservationKind, bytes: Int64) async -> BudgetError? {
        do {
            _ = try await budget.reserve(kind: kind, bytes: bytes)
            return nil
        } catch let error as BudgetError {
            return error
        } catch {
            return nil
        }
    }

    /// Rejects invalid amounts, per-category excesses and a ninth maximum-sized asset.
    @Test func testOverBudgetAndPerKindCaps() async throws {
        let budget = MemoryBudget()
        #expect(await reservationError(budget, kind: .image, bytes: 0) == .invalidReservation)
        #expect(await reservationError(budget, kind: .image, bytes: -1) == .invalidReservation)
        #expect(await reservationError(budget, kind: .image, bytes: Int64(Limits.perAssetMaxBytes) + 1) == .overReservation)
        #expect(await reservationError(budget, kind: .fileDownload, bytes: Int64(Limits.perAssetMaxBytes) + 1) == .overReservation)
        #expect(await reservationError(budget, kind: .chatResponse, bytes: Int64(Limits.chatSSEBodyMaxBytes) + 1) == .overReservation)
        #expect(await reservationError(budget, kind: .attachment, bytes: Int64(Limits.totalAttachmentBytes) + 1) == .overReservation)

        let maximumAsset = Int64(Limits.perAssetMaxBytes)
        var reservations: [Reservation] = []
        for _ in 0..<8 { reservations.append(try await budget.reserve(kind: .image, bytes: maximumAsset)) }
        #expect(await budget.reservedBytes == Int64(Limits.sessionPayloadBudgetBytes))
        #expect(await reservationError(budget, kind: .fileDownload, bytes: 1) == .overBudget)
        for reservation in reservations { await budget.release(reservation) }
        #expect(await budget.reservedBytes == 0)
    }

    /// Confirms the actor serializes racing requests and admits no more than the shared session cap.
    @Test func testConcurrentReservesNeverExceedBudget() async {
        let budget = MemoryBudget()
        let outcomes = await withTaskGroup(of: Bool.self, returning: [Bool].self) { group in
            for _ in 0..<300 {
                group.addTask {
                    do {
                        _ = try await budget.reserve(kind: .attachment, bytes: 1 * 1024 * 1024)
                        return true
                    } catch BudgetError.overBudget {
                        return false
                    } catch {
                        return false
                    }
                }
            }
            var values: [Bool] = []
            for await value in group { values.append(value) }
            return values
        }
        #expect(outcomes.count == 300)
        #expect(outcomes.filter { $0 }.count == 256)
        #expect(await budget.reservedBytes == Int64(Limits.sessionPayloadBudgetBytes))
    }

    /// Charges retained payload and active work against one ceiling and preserves state after rejected growth.
    @Test func testRetainedAndActiveReservationsShareOneCeiling() async throws {
        let budget = MemoryBudget()
        let limit = Int64(Limits.sessionPayloadBudgetBytes)
        #expect(budget.replaceRetainedPayloadBytes(limit - 1_024))

        let reservation = try await budget.reserve(kind: .chatResponse, bytes: 1_024)

        #expect(await budget.usedBytes == limit)
        #expect(!(budget.replaceRetainedPayloadBytes(limit - 1_023)))
        #expect(await budget.retainedBytes == limit - 1_024)
        await budget.release(reservation)
        #expect(await budget.usedBytes == limit - 1_024)
        #expect(budget.replaceRetainedPayloadBytes(0))
        #expect(await budget.usedBytes == 0)
    }

    /// Shrinks decode-phase accounting atomically so a large validated result can transfer into retained state.
    @Test func testImageDecodePeakShrinksBeforeLargeRetainedTransfer() async throws {
        let budget = MemoryBudget()
        let mebibyte: Int64 = 1024 * 1024
        let (pixelBytes, pixelOverflow) = Int64(Limits.generatedImageMaxPixels).multipliedReportingOverflow(by: 4)
        #expect(!pixelOverflow)
        let fullDecodePeak = Int64(Limits.imageResponseMaxBytes)
            + Int64(Limits.perAssetMaxBytes)
            + pixelBytes
            + Int64(Limits.perAssetMaxBytes)
            + Int64(Limits.requestBodyMaxBytes)
        #expect(fullDecodePeak <= Int64(Limits.sessionPayloadBudgetBytes))

        let decodeReservation = try await budget.reserveOperationPeak(bytes: fullDecodePeak)
        let retainedImageAndHistory: Int64 = 180 * mebibyte
        #expect(!budget.replaceRetainedPayloadBytes(retainedImageAndHistory))
        #expect(await budget.retainedBytes == 0)

        let sourceAndConvertedPayload: Int64 = 64 * mebibyte
        let transferReservation = try await budget.shrinkOperationPeak(
            decodeReservation,
            to: sourceAndConvertedPayload
        )
        #expect(await budget.reservedBytes == sourceAndConvertedPayload)
        #expect(budget.replaceRetainedPayloadBytes(retainedImageAndHistory))
        #expect(await budget.usedBytes == sourceAndConvertedPayload + retainedImageAndHistory)

        // The pre-shrink token cannot release the resized live reservation.
        await budget.release(decodeReservation)
        #expect(await budget.reservedBytes == sourceAndConvertedPayload)
        await budget.release(transferReservation)
        #expect(await budget.usedBytes == retainedImageAndHistory)
        #expect(budget.replaceRetainedPayloadBytes(0))
        #expect(await budget.usedBytes == 0)
    }
}
