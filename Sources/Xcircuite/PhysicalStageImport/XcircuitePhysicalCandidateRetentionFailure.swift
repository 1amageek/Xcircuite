import CircuiteFoundation
import DesignDatabaseCore

public enum XcircuitePhysicalCandidateRetentionFailure: Codable, Sendable, Equatable {
    case invalidIntentVersion(Int)
    case mountMismatch
    case evidenceMismatch
    case candidateNotCommitted
    case commitScopeMismatch
    case databaseMismatch
    case missingAuthorizationGrant(DesignDatabaseAuthorizationGrant)
    case resultMismatch(String)
    case reconciliationLostOperation(DesignDatabaseOperationReference)
    case database(DesignDatabaseError)
    case requestAssemblyFailed(String)
}
