import Database
import DesignDatabaseCore
import DesignDatabaseRuntime
import Foundation

public struct XcircuiteManagedLocalSQLiteContainerProvider:
    DesignDatabaseRuntimeOwnedContainerProviding
{
    public let rootDirectory: URL

    private let security: SecurityConfiguration
    private let monotonicClock: any StorageMonotonicClock
    private let wallClock: any WallClock

    public init(
        rootDirectory: URL,
        security: SecurityConfiguration = .enabled(adminRoles: [
            DesignDatabaseRuntimeStorageSecurity.administratorRole,
        ]),
        monotonicClock: any StorageMonotonicClock = XcircuiteDatabaseMonotonicClock(),
        wallClock: any WallClock = XcircuiteDatabaseWallClock()
    ) throws(XcircuiteManagedLocalSQLiteProviderError) {
        let standardizedRoot = rootDirectory.standardizedFileURL
        guard standardizedRoot.isFileURL,
              standardizedRoot.path(percentEncoded: false).hasPrefix("/") else {
            throw .invalidRootDirectory(rootDirectory.absoluteString)
        }
        self.rootDirectory = standardizedRoot
        self.security = security
        self.monotonicClock = monotonicClock
        self.wallClock = wallClock
    }

    public func openContainer(
        for locator: DesignDatabaseLocator,
        registration: DesignDatabaseRuntimeRegistrationBundle
    ) async throws(DesignDatabaseRuntimeError) -> DBContainer {
        throw .containerProviderFailed(reason: XcircuiteManagedLocalSQLiteProviderError.ownedContainerRequired.localizedDescription)
    }

    public func openOwnedContainer(for locator: DesignDatabaseLocator, registration: DesignDatabaseRuntimeRegistrationBundle)
        async throws(DesignDatabaseRuntimeError) -> any DesignDatabaseRuntimeOwnedContainer {
        try await openOwnedContainer(for: locator, registration: registration, mode: .shared)
    }

    func openOwnedContainer(for locator: DesignDatabaseLocator, registration: DesignDatabaseRuntimeRegistrationBundle,
                            mode: XcircuiteManagedLocalSQLiteBackingLease.Mode)
        async throws(DesignDatabaseRuntimeError) -> any DesignDatabaseRuntimeOwnedContainer {
        let lease: XcircuiteManagedLocalSQLiteBackingLease
        do {
            lease = try XcircuiteManagedLocalSQLiteBackingLease(rootDirectory: rootDirectory, locator: locator,
                databaseURL: databaseURL(for: locator), mode: mode)
        } catch { throw .containerProviderFailed(reason: String(describing: error)) }
        var opened: DBContainer?
        do {
            try await lease.validateBacking()
            let container = try await DBContainer.sqlite(for: registration.schema,
                path: lease.databaseURL.path(percentEncoded: false), monotonicClock: monotonicClock,
                wallClock: wallClock, runtimeConfiguration: registration.runtimeConfiguration, security: security)
            opened = container
            try await lease.validateBacking(databaseMustExist: true)
            let owned = XcircuiteManagedLocalSQLiteOwnedContainer(container: container, lease: lease)
            if mode == .exclusive { return XcircuiteManagedLocalSQLiteExclusiveContainer(owned: owned) }
            return owned
        } catch {
            let primary = error
            if let opened { await opened.shutdown() }
            do { try await lease.release() }
            catch { throw .containerProviderFailed(reason: "Container construction failed: \(primary); lease cleanup failed: \(error)") }
            throw .containerProviderFailed(reason: String(describing: primary))
        }
    }

    public func databaseURL(
        for locator: DesignDatabaseLocator
    ) throws(XcircuiteManagedLocalSQLiteProviderError) -> URL {
        var directory = rootDirectory.appendingPathComponent(
            locator.namespace,
            isDirectory: true
        )
        for segment in locator.segments.dropLast() {
            directory.appendPathComponent(segment, isDirectory: true)
        }
        guard let databaseName = locator.segments.last else {
            throw .invalidRootDirectory(rootDirectory.path(percentEncoded: false))
        }
        return directory.appendingPathComponent(
            databaseName + ".sqlite",
            isDirectory: false
        )
    }
}
