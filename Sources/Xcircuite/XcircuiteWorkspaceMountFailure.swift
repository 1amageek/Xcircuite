import DesignDatabaseCore

public enum XcircuiteWorkspaceMountFailure: Error, Sendable, Equatable {
    case providerProfileUnavailable(XcircuiteDatabaseProviderProfileID)
    case invalidLocator(String)
    case invalidCapabilityContract(String)
    case database(DesignDatabaseError)
}
