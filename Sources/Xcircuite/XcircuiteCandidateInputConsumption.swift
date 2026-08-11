import CircuiteFoundation
import DesignFlowKernel

public struct XcircuiteCandidateInputConsumption: Sendable, Hashable, Codable {
    public static let currentSchemaVersion = 2

    public let schemaVersion: Int
    public let runID: String
    public let stageID: String
    public let stageExecutionAttemptID: FlowStageExecutionAttemptID
    public let contextArtifact: ArtifactReference
    public let inputArtifacts: [ArtifactReference]

    public init(
        runID: String,
        stageID: String,
        stageExecutionAttemptID: FlowStageExecutionAttemptID,
        contextArtifact: ArtifactReference,
        inputArtifacts: [ArtifactReference]
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.runID = runID
        self.stageID = stageID
        self.stageExecutionAttemptID = stageExecutionAttemptID
        self.contextArtifact = contextArtifact
        self.inputArtifacts = inputArtifacts
    }
}
