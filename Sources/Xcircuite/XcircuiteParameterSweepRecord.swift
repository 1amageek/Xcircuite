import DesignDatabaseCore
import DesignFlowKernel

/// The durable record of one parameter sweep.
public struct XcircuiteParameterSweepRecord: Codable, Sendable, Hashable {
    /// The schema version of the encoded record.
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let status: XcircuiteParameterSweepStatus
    public let runID: String
    public let author: FlowRunActor
    public let completionRule: XcircuiteParameterSweepCompletionRule
    public let databaseID: DesignDatabaseID
    public let baseRevision: DesignRevisionReference
    public let operationID: DesignDatabaseOperationID
    /// The retained definition that the outcomes answer.
    public let definitionArtifact: FlowArtifactBinding
    /// One outcome per requested point, in request order.
    public let outcomes: [XcircuiteParameterSweepPointOutcome]

    init(
        status: XcircuiteParameterSweepStatus,
        request: XcircuiteParameterSweepRequest,
        definitionArtifact: FlowArtifactBinding,
        outcomes: [XcircuiteParameterSweepPointOutcome]
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.status = status
        runID = request.runID
        author = request.definition.author
        completionRule = request.definition.completionRule
        databaseID = request.editScope.databaseID
        baseRevision = request.editScope.baseRevision
        operationID = request.editScope.operationID
        self.definitionArtifact = definitionArtifact
        self.outcomes = outcomes
    }
}
