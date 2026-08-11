import DesignFlowKernel

public struct XcircuiteVerificationDispatchResult: Sendable, Hashable, Codable {
    public let flowResult: FlowRunResult
    public let evidenceBinding: FlowCandidateEvidenceBinding

    public init(
        flowResult: FlowRunResult,
        evidenceBinding: FlowCandidateEvidenceBinding
    ) {
        self.flowResult = flowResult
        self.evidenceBinding = evidenceBinding
    }
}
