public enum XcircuiteCandidateVerificationContextArtifactError:
    Error, Sendable, Hashable {
    case logicalIDMismatch(expected: String, actual: String)
    case logicalIDDerivationFailed(String)
    case artifactVerificationFailed(XcircuiteArtifactBindingVerificationError)
    case decodeFailed(String)
    case invalidContext(XcircuiteCandidateVerificationContextValidationError)
}
