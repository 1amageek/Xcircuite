import CoreSpice
import Synchronization

final class ProfileDatabaseDispatchSpy: SPICENativeExecuting {
    private let state = Mutex(0)
    var count: Int { state.withLock { $0 } }
    func execute(_ prepared: PreparedNativeSPICESimulation, cancellation: CancellationToken) async throws(SPICENativeExecutionError) -> SPICENativeSimulationOutput {
        state.withLock { $0 += 1 }
        return try await SPICENativeSimulation().execute(prepared, cancellation: cancellation)
    }
}
