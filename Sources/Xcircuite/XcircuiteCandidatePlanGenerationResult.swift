import Foundation
import CircuiteFoundation
import DesignFlowKernel

public struct XcircuiteCandidatePlanGenerationResult: Codable, Sendable, Hashable {
    public static let currentSchemaVersion = 2

    public var schemaVersion: Int
    public var status: String
    public var runID: String
    public var problemID: String
    public var planID: String
    public var executionReadiness: String
    public var problemPath: String
    public var candidatePlanArtifact: FlowArtifactBinding
    public var problemTranslationAuditArtifact: FlowArtifactBinding?
    public var actionDomainSnapshotArtifact: FlowArtifactBinding?
    public var symbolicPlannerTrace: XcircuiteSymbolicPlannerTrace?
    public var symbolicPlannerTraceArtifact: FlowArtifactBinding?

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        status: String,
        runID: String,
        problemID: String,
        planID: String,
        executionReadiness: String,
        problemPath: String,
        candidatePlanArtifact: FlowArtifactBinding,
        problemTranslationAuditArtifact: FlowArtifactBinding? = nil,
        actionDomainSnapshotArtifact: FlowArtifactBinding? = nil,
        symbolicPlannerTrace: XcircuiteSymbolicPlannerTrace? = nil,
        symbolicPlannerTraceArtifact: FlowArtifactBinding? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.status = status
        self.runID = runID
        self.problemID = problemID
        self.planID = planID
        self.executionReadiness = executionReadiness
        self.problemPath = problemPath
        self.candidatePlanArtifact = candidatePlanArtifact
        self.problemTranslationAuditArtifact = problemTranslationAuditArtifact
        self.actionDomainSnapshotArtifact = actionDomainSnapshotArtifact
        self.symbolicPlannerTrace = symbolicPlannerTrace
        self.symbolicPlannerTraceArtifact = symbolicPlannerTraceArtifact
    }
}
