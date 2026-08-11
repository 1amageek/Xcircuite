import DesignDatabaseCore
import DesignFlowKernel

public struct XcircuiteDatabaseNumericRepairLoopIterationRecord:
    Sendable,
    Hashable,
    Codable
{
    public let iterationIndex: Int
    public let childRunID: String
    public let childOperationID: DesignDatabaseOperationID
    public let sourceCandidateID: String
    public let status: XcircuiteDatabaseNumericRepairLoopIterationStatus
    public let patchedNetlistArtifact: FlowArtifactBinding
    public let candidatePlanArtifact: FlowArtifactBinding
    public let mutationPlanArtifact: FlowArtifactBinding
    public let commitExecutionArtifact: FlowArtifactBinding
    public let commitResult: DesignCommitResult
    public let revisionDiffArtifact: FlowArtifactBinding?
    public let verificationEvidenceArtifact: FlowArtifactBinding?
    public let verificationRejectionArtifact: FlowArtifactBinding?
    public let verificationRuntimeArtifact: FlowArtifactBinding?
    public let verificationRequestArtifact: FlowArtifactBinding?
    public let diagnostics: [FlowDiagnostic]
}
