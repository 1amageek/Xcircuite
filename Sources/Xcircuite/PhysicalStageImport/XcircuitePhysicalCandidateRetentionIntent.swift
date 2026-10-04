import CircuiteFoundation
import DesignDatabaseCore

/// Caller authority bound to the candidate that the commit receipt actually names.
public struct XcircuitePhysicalCandidateRetentionIntent: Codable, Sendable, Hashable {
    public static let currentSchemaVersion = 1
    public let schemaVersion: Int
    public let targetMountID: XcircuiteDatabaseMountID
    public let operationID: DesignDatabaseOperationID
    public let claimID: DesignRevisionRetentionID
    public let reason: DesignRevisionRetentionReason
    public let evidenceDigest: ContentDigest

    public init(targetMountID: XcircuiteDatabaseMountID,
                operationID: DesignDatabaseOperationID, claimID: DesignRevisionRetentionID,
                reason: DesignRevisionRetentionReason, evidenceDigest: ContentDigest) {
        schemaVersion = Self.currentSchemaVersion; self.targetMountID = targetMountID
        self.operationID = operationID; self.claimID = claimID
        self.reason = reason; self.evidenceDigest = evidenceDigest
    }
}
