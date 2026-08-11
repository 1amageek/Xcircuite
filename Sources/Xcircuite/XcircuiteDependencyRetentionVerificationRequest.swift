import CircuiteFoundation
import DesignDatabaseCore

public struct XcircuiteDependencyRetentionVerificationRequest:
    Sendable,
    Hashable,
    Codable
{
    public let sourceRevision: DesignRevisionReference
    public let dependencyID: DesignDependencyID
    public let target: DesignDependencyTarget
    public let contractIdentity: String

    public init(
        sourceRevision: DesignRevisionReference,
        dependencyID: DesignDependencyID,
        target: DesignDependencyTarget,
        contractIdentity: String
    ) {
        self.sourceRevision = sourceRevision
        self.dependencyID = dependencyID
        self.target = target
        self.contractIdentity = contractIdentity
    }
}
