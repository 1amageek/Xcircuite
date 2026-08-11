import CircuiteFoundation
import DesignDatabaseCore

public struct XcircuiteDependencyInterfaceVerificationReceipt:
    Sendable,
    Hashable,
    Codable
{
    public let target: DesignDependencyTarget
    public let interfaceDigest: ContentDigest
    public let verifierIdentity: String
    public let evidenceReference: ArtifactReference

    public init(
        target: DesignDependencyTarget,
        interfaceDigest: ContentDigest,
        verifierIdentity: String,
        evidenceReference: ArtifactReference
    ) {
        self.target = target
        self.interfaceDigest = interfaceDigest
        self.verifierIdentity = verifierIdentity
        self.evidenceReference = evidenceReference
    }
}
