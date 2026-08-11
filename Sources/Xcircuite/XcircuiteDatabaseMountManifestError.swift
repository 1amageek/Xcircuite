import CircuiteFoundation
import Foundation

public enum XcircuiteDatabaseMountManifestError:
    Error,
    Sendable,
    Hashable,
    LocalizedError
{
    case emptyToken(field: String)
    case invalidToken(field: String, value: String)
    case tokenTooLong(field: String, maximumUTF8Bytes: Int, actualUTF8Bytes: Int)
    case emptyAvailabilitySegments
    case tooManyAvailabilitySegments(maximum: Int, actual: Int)
    case duplicateMountID(XcircuiteDatabaseMountID)
    case duplicateMountAlias(XcircuiteDatabaseMountAlias)
    case duplicateExpectedDatabaseID(DesignDatabaseID)
    case mountNotFound(XcircuiteDatabaseMountID)
    case duplicateRequiredFeatureCapability(
        mountID: XcircuiteDatabaseMountID,
        capabilityID: DesignCapabilityID
    )
    case nonRequiredFeatureCapability(
        mountID: XcircuiteDatabaseMountID,
        capabilityID: DesignCapabilityID
    )
    case nonCanonicalRequiredFeatureCapabilities(XcircuiteDatabaseMountID)
    case nonCanonicalDatabaseMountOrder

    public var errorDescription: String? {
        switch self {
        case .emptyToken(let field):
            return "\(field) must not be empty."
        case .invalidToken(let field, let value):
            return "\(field) contains an invalid token: \(value)"
        case .tokenTooLong(let field, let maximumUTF8Bytes, let actualUTF8Bytes):
            return "\(field) exceeds \(maximumUTF8Bytes) UTF-8 bytes; found \(actualUTF8Bytes)."
        case .emptyAvailabilitySegments:
            return "Database availability reference must contain at least one logical segment."
        case .tooManyAvailabilitySegments(let maximum, let actual):
            return "Database availability reference supports at most \(maximum) segments; found \(actual)."
        case .duplicateMountID(let mountID):
            return "Database mount ID '\(mountID.rawValue)' must be unique."
        case .duplicateMountAlias(let alias):
            return "Database mount alias '\(alias.rawValue)' must be unique."
        case .duplicateExpectedDatabaseID(let databaseID):
            return "Expected database ID '\(databaseID)' must be mounted at most once."
        case .mountNotFound(let mountID):
            return "Database mount '\(mountID.rawValue)' was not found."
        case .duplicateRequiredFeatureCapability(let mountID, let capabilityID):
            return "Database mount '\(mountID.rawValue)' contains duplicate required capability "
                + "'\(capabilityID.rawValue)'."
        case .nonRequiredFeatureCapability(let mountID, let capabilityID):
            return "Database mount '\(mountID.rawValue)' lists capability "
                + "'\(capabilityID.rawValue)' as optional in requiredFeatureCapabilities."
        case .nonCanonicalRequiredFeatureCapabilities(let mountID):
            return "Database mount '\(mountID.rawValue)' requiredFeatureCapabilities "
                + "must be sorted by capability ID."
        case .nonCanonicalDatabaseMountOrder:
            return "Database mounts must be sorted by mount ID."
        }
    }
}
