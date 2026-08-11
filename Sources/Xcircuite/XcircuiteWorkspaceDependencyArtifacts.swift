import DesignFlowKernel

public struct XcircuiteWorkspaceDependencyArtifacts: Sendable, Hashable {
    public let graph: FlowArtifactBinding
    public let resolutionEvidence: FlowArtifactBinding

    public init(
        graph: FlowArtifactBinding,
        resolutionEvidence: FlowArtifactBinding
    ) {
        self.graph = graph
        self.resolutionEvidence = resolutionEvidence
    }
}
