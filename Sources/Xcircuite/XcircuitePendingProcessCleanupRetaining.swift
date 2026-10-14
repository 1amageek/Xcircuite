import Foundation
import SignoffToolSupport

/// Host lifetime owner for cleanup that cannot finish within its caller budget.
public protocol XcircuitePendingProcessCleanupRetaining: Sendable {
    func reservePendingProcessCleanupSlot() async throws -> UUID
    func releasePendingProcessCleanupSlot(_ reservation: UUID) async
    func retainPendingProcessCleanup(_ failure: TimedProcessFailure, reservation: UUID) async throws
    func takePendingProcessCleanupFailures() async -> [TimedProcessFailure]
}
