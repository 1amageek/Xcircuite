import DesignDatabaseCore

public enum XcircuiteRevisionRetentionExecutorError: Error, Sendable {
    case missingAuthorizationGrant(DesignDatabaseAuthorizationGrant)
    case resultMismatch(String)
    case reconciliationLostOperation(DesignDatabaseOperationReference)
    case database(DesignDatabaseError)
}
