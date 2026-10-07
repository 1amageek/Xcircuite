import Database
import DesignDatabaseCore
import DesignDatabaseRuntime
import Foundation

/// Selects exclusive participating local access before issuing maintenance authority.
public struct XcircuiteManagedLocalSQLiteMaintenanceContainerProvider: DesignDatabaseRuntimeOwnedContainerProviding {
    private let provider: XcircuiteManagedLocalSQLiteContainerProvider

    public init(
        rootDirectory: URL,
        security: SecurityConfiguration = .enabled(adminRoles: [DesignDatabaseRuntimeStorageSecurity.administratorRole]),
        monotonicClock: any StorageMonotonicClock = XcircuiteDatabaseMonotonicClock(),
        wallClock: any WallClock = XcircuiteDatabaseWallClock()
    ) throws(XcircuiteManagedLocalSQLiteProviderError) {
        provider = try XcircuiteManagedLocalSQLiteContainerProvider(rootDirectory: rootDirectory,
            security: security, monotonicClock: monotonicClock, wallClock: wallClock)
    }

    public func openOwnedContainer(for locator: DesignDatabaseLocator, registration: DesignDatabaseRuntimeRegistrationBundle)
        async throws(DesignDatabaseRuntimeError) -> any DesignDatabaseRuntimeOwnedContainer {
        try await provider.openOwnedContainer(for: locator, registration: registration, mode: .exclusive)
    }

    public func openContainer(for locator: DesignDatabaseLocator, registration: DesignDatabaseRuntimeRegistrationBundle)
        async throws(DesignDatabaseRuntimeError) -> DBContainer {
        throw .containerProviderFailed(reason: XcircuiteManagedLocalSQLiteProviderError.ownedContainerRequired.localizedDescription)
    }
}
