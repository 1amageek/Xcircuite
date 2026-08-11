import DesignDatabaseCore

public protocol XcircuiteMutationPlanCompiling: Sendable {
    /// Compiles one mutation plan against the executor-owned exact base snapshot.
    ///
    /// The compiler may issue bounded semantic queries during this call. It must not
    /// retain the view beyond the call; the candidate executor owns its lifetime.
    func compileMutationPlan(
        _ request: XcircuiteMutationPlanCompilationRequest,
        baseSnapshot: DesignReadSnapshotView
    ) async throws -> DesignMutationPlan
}
