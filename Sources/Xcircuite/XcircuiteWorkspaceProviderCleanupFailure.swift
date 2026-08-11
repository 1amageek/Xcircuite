public struct XcircuiteWorkspaceProviderCleanupFailure:
    Sendable,
    Hashable,
    Codable,
    Comparable
{
    public let providerProfileID: XcircuiteDatabaseProviderProfileID
    public let reason: String

    public init(
        providerProfileID: XcircuiteDatabaseProviderProfileID,
        reason: String
    ) {
        self.providerProfileID = providerProfileID
        self.reason = reason
    }

    public static func < (
        lhs: XcircuiteWorkspaceProviderCleanupFailure,
        rhs: XcircuiteWorkspaceProviderCleanupFailure
    ) -> Bool {
        if lhs.providerProfileID != rhs.providerProfileID {
            return lhs.providerProfileID < rhs.providerProfileID
        }
        return lhs.reason < rhs.reason
    }

    public var diagnosticDescription: String {
        "\(providerProfileID.rawValue): \(reason)"
    }
}
