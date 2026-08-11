import CircuiteFoundation
import DesignDatabaseCore
import DesignFlowKernel

public struct XcircuiteDatabaseNumericRepairLoopRecord:
    Sendable,
    Hashable,
    Codable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let status: XcircuiteDatabaseNumericRepairLoopStatus
    public let parentRunID: String
    public let databaseID: DesignDatabaseID
    public let baseRevision: DesignRevisionReference
    public let parentOperationID: DesignDatabaseOperationID
    public let candidateSetArtifact: FlowArtifactBinding
    public let iterations: [XcircuiteDatabaseNumericRepairLoopIterationRecord]

    public init(
        status: XcircuiteDatabaseNumericRepairLoopStatus,
        parentRunID: String,
        databaseID: DesignDatabaseID,
        baseRevision: DesignRevisionReference,
        parentOperationID: DesignDatabaseOperationID,
        candidateSetArtifact: FlowArtifactBinding,
        iterations: [XcircuiteDatabaseNumericRepairLoopIterationRecord]
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.status = status
        self.parentRunID = parentRunID
        self.databaseID = databaseID
        self.baseRevision = baseRevision
        self.parentOperationID = parentOperationID
        self.candidateSetArtifact = candidateSetArtifact
        self.iterations = iterations
    }
}
