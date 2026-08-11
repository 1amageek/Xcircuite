import CircuiteFoundation
import DesignDatabaseCore

public struct XcircuiteDesignEditScope: Codable, Sendable, Hashable {
    public let targetMountID: XcircuiteDatabaseMountID
    public let databaseID: DesignDatabaseID
    public let baseRevision: DesignRevisionReference
    public let dependencyRootDigest: ContentDigest
    public let semanticGraphDigest: ContentDigest
    public let resolutionEvidenceDigest: ContentDigest
    public let operationID: DesignDatabaseOperationID
    public let budget: XcircuiteDesignEditBudget

    public init(
        targetMountID: XcircuiteDatabaseMountID,
        databaseID: DesignDatabaseID,
        baseRevision: DesignRevisionReference,
        dependencyRootDigest: ContentDigest,
        semanticGraphDigest: ContentDigest,
        resolutionEvidenceDigest: ContentDigest,
        operationID: DesignDatabaseOperationID,
        budget: XcircuiteDesignEditBudget
    ) throws {
        guard baseRevision.databaseID == databaseID else {
            throw XcircuiteDesignEditScopeError.baseRevisionDatabaseMismatch
        }
        self.targetMountID = targetMountID
        self.databaseID = databaseID
        self.baseRevision = baseRevision
        self.dependencyRootDigest = dependencyRootDigest
        self.semanticGraphDigest = semanticGraphDigest
        self.resolutionEvidenceDigest = resolutionEvidenceDigest
        self.operationID = operationID
        self.budget = budget
    }
}
