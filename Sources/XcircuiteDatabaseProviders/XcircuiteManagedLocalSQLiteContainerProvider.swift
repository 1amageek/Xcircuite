import Database
import DesignDatabaseCore
import DesignDatabaseRuntime
import Foundation

public struct XcircuiteManagedLocalSQLiteContainerProvider:
    DesignDatabaseRuntimeContainerProviding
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
        do {
            let databaseURL = try databaseURL(for: locator)
            try FileManager.default.createDirectory(
                at: databaseURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            return try await DBContainer.sqlite(
                for: registration.schema,
                path: databaseURL.path(percentEncoded: false),
                monotonicClock: monotonicClock,
                wallClock: wallClock,
                runtimeConfiguration: registration.runtimeConfiguration,
                security: security
            )
        } catch let error as DesignDatabaseRuntimeError {
            throw error
        } catch {
            throw .containerProviderFailed(reason: String(describing: error))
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
