import CircuiteFoundation
import DesignDatabaseCore

public enum XcircuiteStageImportPlanningError: Error, Sendable, Hashable {
    case invalidContextSchemaVersion(expected: Int, actual: Int)
    case invalidContextField(String)
    case contextSchemaReferenceMissing(artifactID: String, schemaID: String)
    case artifactMissing(logicalID: String)
    case duplicateArtifact(logicalID: String)
    case artifactDescriptorMismatch(logicalID: String)
    case artifactBudgetExceeded(actual: UInt64, maximum: UInt64)
    case artifactReadFailed(logicalID: String, reason: String)
    case artifactIdentityMismatch(logicalID: String)
    case artifactDecodeFailed(logicalID: String, reason: String)
    case facetRootMissing(DesignFacetID)
    case facetRootMismatch(
        facetID: DesignFacetID,
        expected: ContentDigest,
        actual: ContentDigest
    )
    case sourceEvidenceDigestFailed(reason: String)
    case domainImportFailed(reason: String)
}
