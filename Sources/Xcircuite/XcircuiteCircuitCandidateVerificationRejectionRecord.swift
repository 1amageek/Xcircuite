import DesignFlowKernel

struct XcircuiteCircuitCandidateVerificationRejectionRecord:
    Sendable,
    Hashable,
    Codable
{
    let runID: String
    let candidatePlanID: String
    let status: FlowRunStatus
    let stageResults: [FlowStageResult]
    let dispatcherError: String
}
