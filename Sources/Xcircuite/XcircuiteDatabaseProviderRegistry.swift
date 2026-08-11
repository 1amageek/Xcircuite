import DesignDatabaseRuntime

public struct XcircuiteDatabaseProviderRegistry: Sendable {
    private let providers: [
        XcircuiteDatabaseProviderProfileID: any DesignDatabaseRuntimeContainerProviding
    ]

    public init(
        _ bindings: [XcircuiteDatabaseProviderBinding]
    ) throws(XcircuiteWorkspaceRuntimeError) {
        var providers: [
            XcircuiteDatabaseProviderProfileID: any DesignDatabaseRuntimeContainerProviding
        ] = [:]
        for binding in bindings {
            guard providers.updateValue(
                binding.containerProvider,
                forKey: binding.profileID
            ) == nil else {
                throw .duplicateProviderProfile(binding.profileID)
            }
        }
        self.providers = providers
    }

    public func provider(
        for profileID: XcircuiteDatabaseProviderProfileID
    ) -> (any DesignDatabaseRuntimeContainerProviding)? {
        providers[profileID]
    }
}
