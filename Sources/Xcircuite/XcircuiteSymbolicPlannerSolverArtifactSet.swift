import CircuiteFoundation
import DesignFlowKernel

public struct XcircuiteSymbolicPlannerSolverArtifactSet: Codable, Sendable, Hashable {
    public var runArtifact: FlowArtifactBinding
    public var standardOutputArtifact: FlowArtifactBinding
    public var standardErrorArtifact: FlowArtifactBinding

    public init(
        runArtifact: FlowArtifactBinding,
        standardOutputArtifact: FlowArtifactBinding,
        standardErrorArtifact: FlowArtifactBinding
    ) {
        self.runArtifact = runArtifact
        self.standardOutputArtifact = standardOutputArtifact
        self.standardErrorArtifact = standardErrorArtifact
    }
}
