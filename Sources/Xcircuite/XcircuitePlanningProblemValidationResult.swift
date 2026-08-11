import CircuiteFoundation
import DesignFlowKernel

public struct XcircuitePlanningProblemValidationResult: Codable, Sendable, Hashable {
    public var schemaVersion: Int
    public var status: String
    public var runID: String
    public var problemID: String
    public var problemPath: String
    public var validation: XcircuitePlanningProblemValidation
    public var validationArtifact: FlowArtifactBinding
    public var problemTranslationAuditArtifact: FlowArtifactBinding?
    public var actionDomainSnapshotArtifact: FlowArtifactBinding?

    public init(
        schemaVersion: Int = 1,
        status: String,
        runID: String,
        problemID: String,
        problemPath: String,
        validation: XcircuitePlanningProblemValidation,
        validationArtifact: FlowArtifactBinding,
        problemTranslationAuditArtifact: FlowArtifactBinding? = nil,
        actionDomainSnapshotArtifact: FlowArtifactBinding? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.status = status
        self.runID = runID
        self.problemID = problemID
        self.problemPath = problemPath
        self.validation = validation
        self.validationArtifact = validationArtifact
        self.problemTranslationAuditArtifact = problemTranslationAuditArtifact
        self.actionDomainSnapshotArtifact = actionDomainSnapshotArtifact
    }
}
