import DesignFlowKernel

public enum XcircuiteCandidateVerificationInput: Sendable, Hashable, Codable {
    case artifact(FlowArtifactBinding)
    case stageArtifact(XcircuiteFlowInputReference.StageArtifact)

    public var declaration: XcircuiteCandidateVerificationInputDeclaration {
        switch self {
        case .artifact(let binding):
            .artifact(binding.reference)
        case .stageArtifact(let selector):
            .stageArtifact(selector)
        }
    }

    var availableArtifact: FlowArtifactBinding? {
        switch self {
        case .artifact(let binding):
            binding
        case .stageArtifact:
            nil
        }
    }
}
