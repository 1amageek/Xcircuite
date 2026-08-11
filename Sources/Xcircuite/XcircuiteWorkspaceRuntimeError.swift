import DesignDatabaseCore
import Foundation

public enum XcircuiteWorkspaceRuntimeError:
    Error,
    Sendable,
    Equatable,
    LocalizedError
{
    case duplicateProviderProfile(XcircuiteDatabaseProviderProfileID)
    case invalidDatabaseCreation(String)
    case databaseCreationProviderUnavailable(
        XcircuiteDatabaseProviderProfileID
    )
    case databaseCreationFailed(
        mountID: XcircuiteDatabaseMountID,
        error: DesignDatabaseError
    )
    case databaseCreationAndCleanupFailed(
        mountID: XcircuiteDatabaseMountID,
        creationFailure: String,
        cleanupFailure: String
    )
    case requiredMountFailed(
        mountID: XcircuiteDatabaseMountID,
        failure: XcircuiteWorkspaceMountFailure,
        cleanupFailures: [XcircuiteWorkspaceProviderCleanupFailure]
    )
    case sessionClosed
    case mountUnavailable(
        mountID: XcircuiteDatabaseMountID,
        failure: XcircuiteWorkspaceMountFailure
    )

    public var errorDescription: String? {
        switch self {
        case .duplicateProviderProfile(let profileID):
            return "Database provider profile '\(profileID.rawValue)' is registered more than once."
        case .invalidDatabaseCreation(let reason):
            return "Database creation request is invalid: \(reason)"
        case .databaseCreationProviderUnavailable(let profileID):
            return "Database creation provider profile '\(profileID.rawValue)' is unavailable."
        case .databaseCreationFailed(let mountID, let error):
            return "Database creation for mount '\(mountID.rawValue)' failed: \(error.localizedDescription)"
        case .databaseCreationAndCleanupFailed(
            let mountID,
            let creationFailure,
            let cleanupFailure
        ):
            return "Database creation for mount '\(mountID.rawValue)' failed: \(creationFailure). Provider cleanup also failed: \(cleanupFailure)"
        case .requiredMountFailed(let mountID, let failure, let cleanupFailures):
            let cleanup = cleanupFailures.isEmpty
                ? ""
                : " Cleanup also failed: "
                    + cleanupFailures.map(\.diagnosticDescription)
                        .joined(separator: ", ") + "."
            return "Required database mount '\(mountID.rawValue)' failed: \(failure).\(cleanup)"
        case .sessionClosed:
            return "The Xcircuite workspace session is closed."
        case .mountUnavailable(let mountID, let failure):
            return "Database mount '\(mountID.rawValue)' is unavailable: \(failure)."
        }
    }
}
