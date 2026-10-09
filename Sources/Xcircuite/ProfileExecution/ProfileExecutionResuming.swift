import DesignFlowKernel

protocol ProfileExecutionResuming: FlowStageExecutor {
    func verifyReuse(stage: FlowStageResult, context: FlowExecutionContext, store: XcircuiteWorkspaceStore) async throws
}
