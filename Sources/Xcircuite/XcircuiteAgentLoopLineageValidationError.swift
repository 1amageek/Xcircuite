import CircuiteFoundation

public enum XcircuiteAgentLoopLineageValidationError: Error, Sendable, Hashable {
    case unsupportedSchemaVersion(Int)
    case emptyIdentity(String)
    case duplicateArtifactLogicalID(String)
    case duplicateArtifactAvailability(String)
    case operationNotBehaviorallyVerified(XcircuiteOperationKey)
    case dependencyResolutionInvalid(String)
    case candidatePlanInvalid(String)
    case mismatch(String)
    case commitNotCommitted
    case verificationInvalid(String)
    case promotionInvalid(String)
    case promotionNotApplied
    case releaseInvalid(String)
    case releaseContentMissing(ArtifactID)
    case artifactReadFailed(role: String, reason: String)
    case artifactPayloadMismatch(role: String)
    case approvalArtifactInvalid(logicalID: String, reason: String)
    case qualificationArtifactInvalid(logicalID: String, reason: String)
}
