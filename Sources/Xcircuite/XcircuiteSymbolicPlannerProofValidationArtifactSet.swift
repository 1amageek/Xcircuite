import CircuiteFoundation
import DesignFlowKernel

public struct XcircuiteSymbolicPlannerProofValidationArtifactSet: Codable, Sendable, Hashable {
    public var validationArtifact: FlowArtifactBinding
    public var standardOutputArtifact: FlowArtifactBinding
    public var standardErrorArtifact: FlowArtifactBinding

    public init(
        validationArtifact: FlowArtifactBinding,
        standardOutputArtifact: FlowArtifactBinding,
        standardErrorArtifact: FlowArtifactBinding
    ) {
        self.validationArtifact = validationArtifact
        self.standardOutputArtifact = standardOutputArtifact
        self.standardErrorArtifact = standardErrorArtifact
    }
}
