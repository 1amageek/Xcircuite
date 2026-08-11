import CircuiteFoundation
import DesignDatabaseCore

public struct XcircuiteDependencyInterfaceVerificationRequest: Sendable {
    public enum Target: Sendable {
        case databaseSnapshot(any DesignReadSnapshotReading)
        case artifact(
            reference: ArtifactReference,
            accessReceipt: ArtifactAccessReceipt
        )
    }

    public let sourceRevision: DesignRevisionReference
    public let dependencyID: DesignDependencyID
    public let semanticRole: String
    public let target: DesignDependencyTarget
    public let expectedInterfaceDigest: ContentDigest
    public let resolvedTarget: Target

    public init(
        sourceRevision: DesignRevisionReference,
        dependencyID: DesignDependencyID,
        semanticRole: String,
        target: DesignDependencyTarget,
        expectedInterfaceDigest: ContentDigest,
        resolvedTarget: Target
    ) {
        self.sourceRevision = sourceRevision
        self.dependencyID = dependencyID
        self.semanticRole = semanticRole
        self.target = target
        self.expectedInterfaceDigest = expectedInterfaceDigest
        self.resolvedTarget = resolvedTarget
    }
}
