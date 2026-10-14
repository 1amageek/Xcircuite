import Foundation
import SignoffToolSupport

/// Pure memory state protected by the workspace store's nonisolated mutex.
struct XcircuitePendingProcessCleanupState: Sendable {
    let maximumCount: Int
    var reservations = Set<UUID>()
    var failures: [UUID: TimedProcessFailure] = [:]
}
