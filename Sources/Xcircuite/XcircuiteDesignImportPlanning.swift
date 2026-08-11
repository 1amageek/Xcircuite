import DesignDatabaseCore
import DesignFlowKernel

public protocol XcircuiteDesignImportPlanning: Sendable {
    /// Compiles one stage result against the executor-owned exact base snapshot.
    ///
    /// The planner may issue bounded semantic queries during this call. It must not
    /// retain the view beyond the call; the candidate executor owns its lifetime.
    func compileImportMutationPlan(
        stageResult: FlowStageResult,
        request: XcircuiteMutationPlanCompilationRequest,
        baseSnapshot: DesignReadSnapshotView
    ) async throws -> DesignMutationPlan
}
