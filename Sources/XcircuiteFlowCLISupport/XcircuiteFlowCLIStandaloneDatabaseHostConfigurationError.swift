import Foundation

public enum XcircuiteFlowCLIStandaloneDatabaseHostConfigurationError:
    Error,
    Sendable,
    Hashable,
    LocalizedError
{
    case unsupportedSchemaVersion(Int)
    case emptyProviderProfiles
    case duplicateProviderProfile(String)
    case nonCanonicalProviderProfiles
    case relativeProviderRoot(profileID: String, path: String)
    case providerRootInsideWorkspaceMetadata(profileID: String, path: String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedSchemaVersion(let version):
            return "Unsupported standalone database host configuration schema version: \(version)."
        case .emptyProviderProfiles:
            return "At least one standalone database provider profile is required."
        case .duplicateProviderProfile(let profileID):
            return "Standalone database provider profile '\(profileID)' is duplicated."
        case .nonCanonicalProviderProfiles:
            return "Standalone database provider profiles must be sorted by profile ID."
        case .relativeProviderRoot(let profileID, let path):
            return "Standalone database provider '\(profileID)' requires an absolute root path: \(path)"
        case .providerRootInsideWorkspaceMetadata(let profileID, let path):
            return "Standalone database provider '\(profileID)' cannot store canonical database state under .xcircuite: \(path)"
        }
    }
}
