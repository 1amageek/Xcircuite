import CircuiteFoundation
import DesignFlowKernel

public struct XcircuiteCandidateVerificationStageInput: Sendable, Hashable, Codable {
    public let stageID: String
    public let context: XcircuiteCandidateVerificationContext
    public let contextArtifact: FlowArtifactBinding
    public let inputs: [XcircuiteCandidateVerificationInput]

    public init(
        stageID: String,
        context: XcircuiteCandidateVerificationContext,
        contextArtifact: FlowArtifactBinding,
        inputs: [XcircuiteCandidateVerificationInput]
    ) {
        self.stageID = stageID
        self.context = context
        self.contextArtifact = contextArtifact
        self.inputs = inputs
    }

    public var artifacts: [FlowArtifactBinding] {
        inputs.compactMap(\.availableArtifact)
    }

    public var flowStageInputBinding: FlowStageInputBinding {
        FlowStageInputBinding(
            stageID: stageID,
            artifacts: [contextArtifact] + artifacts
        )
    }
}
