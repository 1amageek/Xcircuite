import DesignFlowKernel

public struct XcircuiteCircuitCandidateVerificationResult:
    Sendable,
    Hashable
{
    public let boundRuntimeSpec: XcircuiteFlowRuntimeSpec
    public let boundRuntimeSpecArtifact: FlowArtifactBinding
    public let flowRequest: FlowOperationRequest
    public let flowRequestArtifact: FlowArtifactBinding
    public let dispatchResult: XcircuiteVerificationDispatchResult
    public let evidenceArtifact: FlowArtifactBinding

    public init(
        boundRuntimeSpec: XcircuiteFlowRuntimeSpec,
        boundRuntimeSpecArtifact: FlowArtifactBinding,
        flowRequest: FlowOperationRequest,
        flowRequestArtifact: FlowArtifactBinding,
        dispatchResult: XcircuiteVerificationDispatchResult,
        evidenceArtifact: FlowArtifactBinding
    ) {
        self.boundRuntimeSpec = boundRuntimeSpec
        self.boundRuntimeSpecArtifact = boundRuntimeSpecArtifact
        self.flowRequest = flowRequest
        self.flowRequestArtifact = flowRequestArtifact
        self.dispatchResult = dispatchResult
        self.evidenceArtifact = evidenceArtifact
    }
}
