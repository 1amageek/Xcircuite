public enum XcircuiteCandidateVerificationStageInputBuilderError:
    Error, Sendable {
    case candidateNotCommitted
    case requirementIsNotFlowStage(String)
    case requirementMissingStageID(String)
    case requirementMissingCanonicalResultLogicalID(String)
    case requirementMissingAttestationLogicalID(String)
    case contextInvalid(XcircuiteCandidateVerificationContextValidationError)
    case encodingFailed(String)
    case persistenceFailed(String)
}
