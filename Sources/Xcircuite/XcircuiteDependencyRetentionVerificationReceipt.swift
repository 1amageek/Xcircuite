import CircuiteFoundation
import DesignDatabaseCore

public struct XcircuiteDependencyRetentionVerificationReceipt:
    Sendable,
    Hashable,
    Codable
{
    public let target: DesignDependencyTarget
    public let contractIdentity: String
    public let authorityIdentity: String
    public let evidenceReference: ArtifactReference

    public init(
        target: DesignDependencyTarget,
        contractIdentity: String,
        authorityIdentity: String,
        evidenceReference: ArtifactReference
    ) {
        self.target = target
        self.contractIdentity = contractIdentity
        self.authorityIdentity = authorityIdentity
        self.evidenceReference = evidenceReference
    }
}
