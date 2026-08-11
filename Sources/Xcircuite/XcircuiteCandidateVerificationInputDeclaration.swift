import CircuiteFoundation

public enum XcircuiteCandidateVerificationInputDeclaration:
    Sendable, Hashable, Codable {
    case artifact(ArtifactReference)
    case stageArtifact(XcircuiteFlowInputReference.StageArtifact)
}
