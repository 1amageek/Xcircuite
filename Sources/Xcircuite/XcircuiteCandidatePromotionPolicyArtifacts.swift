import DesignFlowKernel

/// Immutable policy artifacts issued by DesignFlowKernel and retained by Xcircuite.
public struct XcircuiteCandidatePromotionPolicyArtifacts:
    Sendable,
    Hashable,
    Codable
{
    public let decision: FlowArtifactBinding
    public let authorization: FlowArtifactBinding

    public init(
        decision: FlowArtifactBinding,
        authorization: FlowArtifactBinding
    ) {
        self.decision = decision
        self.authorization = authorization
    }
}
