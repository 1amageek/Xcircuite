import DesignFlowKernel

public struct XcircuiteVerificationDispatchRequest: Sendable, Hashable, Codable {
    public let commitExecution: XcircuiteCandidateCommitExecution
    public let commitExecutionArtifact: FlowArtifactBinding
    public let stageInputs: [XcircuiteCandidateVerificationStageInput]
    public let flowRequest: FlowOperationRequest
    public let maximumArtifactByteCount: UInt64

    public init(
        commitExecution: XcircuiteCandidateCommitExecution,
        commitExecutionArtifact: FlowArtifactBinding,
        stageInputs: [XcircuiteCandidateVerificationStageInput],
        flowRequest: FlowOperationRequest,
        maximumArtifactByteCount: UInt64 = 16 * 1_024 * 1_024
    ) {
        self.commitExecution = commitExecution
        self.commitExecutionArtifact = commitExecutionArtifact
        self.stageInputs = stageInputs
        self.flowRequest = flowRequest
        self.maximumArtifactByteCount = maximumArtifactByteCount
    }
}
