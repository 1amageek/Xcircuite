import DesignDatabaseRuntime

public struct XcircuiteDatabaseProviderBinding: Sendable {
    public let profileID: XcircuiteDatabaseProviderProfileID
    public let containerProvider: any DesignDatabaseRuntimeContainerProviding

    public init(
        profileID: XcircuiteDatabaseProviderProfileID,
        containerProvider: any DesignDatabaseRuntimeContainerProviding
    ) {
        self.profileID = profileID
        self.containerProvider = containerProvider
    }
}
