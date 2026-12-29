import DesignFlowKernel

struct XcircuiteCircuitCandidateVerificationRejectionRecord:
    Sendable,
    Hashable,
    Codable
{
    let runID: String
    let designChangeID: String
    let status: FlowRunStatus
    let stageResults: [FlowStageResult]
    let dispatcherError: String
}
