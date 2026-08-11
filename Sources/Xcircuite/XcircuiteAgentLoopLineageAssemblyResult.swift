import DesignFlowKernel

public struct XcircuiteAgentLoopLineageAssemblyResult: Sendable, Hashable {
    public let lineage: XcircuiteAgentLoopLineage
    public let artifact: FlowArtifactBinding

    public init(
        lineage: XcircuiteAgentLoopLineage,
        artifact: FlowArtifactBinding
    ) {
        self.lineage = lineage
        self.artifact = artifact
    }
}
