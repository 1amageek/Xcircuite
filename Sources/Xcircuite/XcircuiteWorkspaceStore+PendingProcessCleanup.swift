import Foundation
import SignoffToolSupport

extension XcircuiteWorkspaceStore: XcircuitePendingProcessCleanupRetaining {
    public nonisolated func reservePendingProcessCleanupSlot() async throws -> UUID {
        try pendingProcessCleanupState.withLock { state in
            guard state.reservations.count < state.maximumCount else {
                throw XcircuiteWorkspaceStoreError.writeFailed("Pending process cleanup capacity exhausted before launch.")
            }
            let reservation = UUID()
            state.reservations.insert(reservation)
            return reservation
        }
    }

    public nonisolated func releasePendingProcessCleanupSlot(_ reservation: UUID) async {
        pendingProcessCleanupState.withLock { state in
            if state.failures[reservation] == nil { state.reservations.remove(reservation) }
        }
    }

    public nonisolated func retainPendingProcessCleanup(_ failure: TimedProcessFailure, reservation: UUID) async throws {
        try pendingProcessCleanupState.withLock { state in
            guard state.reservations.contains(reservation), failure.cleanupHandle != nil else {
                throw XcircuiteWorkspaceStoreError.writeFailed("Pending cleanup requires a live admission slot and handle.")
            }
            state.failures[reservation] = failure
        }
    }

    /// Runtime transfers the owned failures to a typed caller error after the kernel joins.
    public nonisolated func takePendingProcessCleanupFailures() async -> [TimedProcessFailure] {
        pendingProcessCleanupState.withLock { state in
            let failures = Array(state.failures.values)
            for key in state.failures.keys { state.reservations.remove(key) }
            state.failures.removeAll()
            return failures
        }
    }
}
