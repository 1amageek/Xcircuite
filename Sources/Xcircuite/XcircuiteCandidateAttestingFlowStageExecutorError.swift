public enum XcircuiteCandidateAttestingFlowStageExecutorError:
    Error, Sendable {
    case contextArtifactCount(Int)
    case contextArtifactInvalid(XcircuiteCandidateVerificationContextArtifactError)
    case contextRunIDMismatch(expected: String, actual: String)
    case contextStageIDMismatch(expected: String, actual: String)
    case missingStageExecutionAttemptID
    case declaredInputsMismatch
    case inputResolutionFailed(
        XcircuiteCandidateVerificationInputResolutionError
    )
    case consumptionEvidenceMissing
    case consumptionEvidenceTooLarge(actual: Int, maximum: UInt64)
    case consumptionEvidenceInvalid(String)
    case consumptionEvidenceMismatch
    case outputLogicalIDAlreadyExists(String)
    case canonicalResultCount(logicalID: String, count: Int)
    case duplicateOutputArtifacts([String])
}
