import DesignFlowKernel

public struct XcircuiteCircuitCandidateVerificationRejection:
    Sendable,
    Hashable
{
    public let boundRuntimeSpec: XcircuiteFlowRuntimeSpec
    public let boundRuntimeSpecArtifact: FlowArtifactBinding
    public let flowRequest: FlowOperationRequest
    public let flowRequestArtifact: FlowArtifactBinding
    public let flowStatus: FlowRunStatus
    public let stageResults: [FlowStageResult]
    public let dispatcherError: XcircuiteVerificationDispatcherError
    public let rejectionArtifact: FlowArtifactBinding

    public init(
        boundRuntimeSpec: XcircuiteFlowRuntimeSpec,
        boundRuntimeSpecArtifact: FlowArtifactBinding,
        flowRequest: FlowOperationRequest,
        flowRequestArtifact: FlowArtifactBinding,
        flowStatus: FlowRunStatus,
        stageResults: [FlowStageResult],
        dispatcherError: XcircuiteVerificationDispatcherError,
        rejectionArtifact: FlowArtifactBinding
    ) {
        self.boundRuntimeSpec = boundRuntimeSpec
        self.boundRuntimeSpecArtifact = boundRuntimeSpecArtifact
        self.flowRequest = flowRequest
        self.flowRequestArtifact = flowRequestArtifact
        self.flowStatus = flowStatus
        self.stageResults = stageResults
        self.dispatcherError = dispatcherError
        self.rejectionArtifact = rejectionArtifact
    }
}
