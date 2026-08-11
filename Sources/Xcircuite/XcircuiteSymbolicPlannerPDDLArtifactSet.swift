import CircuiteFoundation
import DesignFlowKernel

public struct XcircuiteSymbolicPlannerPDDLArtifactSet: Codable, Sendable, Hashable {
    public var domainArtifact: FlowArtifactBinding
    public var problemArtifact: FlowArtifactBinding
    public var exportArtifact: FlowArtifactBinding

    public init(
        domainArtifact: FlowArtifactBinding,
        problemArtifact: FlowArtifactBinding,
        exportArtifact: FlowArtifactBinding
    ) {
        self.domainArtifact = domainArtifact
        self.problemArtifact = problemArtifact
        self.exportArtifact = exportArtifact
    }
}
