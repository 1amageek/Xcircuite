import CircuiteFoundation

public enum XcircuiteOperationReadinessEvidenceVerificationError:
    Error,
    Sendable,
    Hashable
{
    case artifactVerificationFailed(
        logicalID: String,
        reason: XcircuiteArtifactBindingVerificationError
    )
    case artifactDecodeFailed(logicalID: String, reason: String)
    case behavioralEvidenceRegistrationMismatch(XcircuiteOperationKey)
    case behavioralExecutionFailed(XcircuiteOperationKey)
    case missingBehavioralExecutionEvidence(XcircuiteOperationKey)
    case duplicateBehavioralExecutionEvidence(ArtifactID)
    case qualificationRegistrationMismatch(XcircuiteOperationKey)
    case qualificationArtifactSetMissing(ArtifactID)
    case duplicateQualificationArtifact(ArtifactID)
    case qualificationValidationFailed(String)
    case qualificationOperationMissing(String)
    case qualificationNotProductionEligible(String)
}
