import DesignFlowKernel

public protocol XcircuiteCandidateVerificationStageInputBuilding: Sendable {
    func build(
        commitExecution: XcircuiteCandidateCommitExecution,
        commitExecutionArtifact: FlowArtifactBinding,
        requirement: XcircuiteVerificationRequirement,
        inputs: [XcircuiteCandidateVerificationInput],
        maximumArtifactByteCount: UInt64
    ) async throws -> XcircuiteCandidateVerificationStageInput
}
