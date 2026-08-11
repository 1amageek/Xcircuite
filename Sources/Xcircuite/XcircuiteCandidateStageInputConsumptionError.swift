import CircuiteFoundation

enum XcircuiteCandidateStageInputConsumptionError: Error, Sendable {
    case contextArtifactCount(Int)
    case contextArtifactInvalid(XcircuiteCandidateVerificationContextArtifactError)
    case runIDMismatch(expected: String, actual: String)
    case stageIDMismatch(expected: String, actual: String)
    case missingStageExecutionAttemptID
    case declaredInputsMismatch
    case consumedInputsMismatch
    case inputResolutionFailed(
        XcircuiteCandidateVerificationInputResolutionError
    )
    case inputIntegrityFailed(artifactID: ArtifactID, issues: [String])
    case encodingFailed(String)
}
