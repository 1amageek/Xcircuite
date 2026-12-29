import DesignDatabaseCore
import DesignFlowKernel

/// What happened to one requested point.
public struct XcircuiteParameterSweepPointOutcome: Codable, Sendable, Hashable {
    public let point: XcircuiteParameterSweepPoint
    public let status: XcircuiteParameterSweepPointStatus
    /// The child run of an evaluated point.
    public let childRunID: String?
    /// The scoped database operation of an evaluated point.
    public let childOperationID: DesignDatabaseOperationID?
    public let candidateNetlistArtifact: FlowArtifactBinding?
    public let designChangeArtifact: FlowArtifactBinding?
    public let mutationPlanArtifact: FlowArtifactBinding?
    public let commitExecutionArtifact: FlowArtifactBinding?
    public let commitResult: DesignCommitResult?
    public let revisionDiffArtifact: FlowArtifactBinding?
    public let verificationEvidenceArtifact: FlowArtifactBinding?
    public let verificationRejectionArtifact: FlowArtifactBinding?
    public let verificationRuntimeArtifact: FlowArtifactBinding?
    public let verificationRequestArtifact: FlowArtifactBinding?
    public let diagnostics: [FlowDiagnostic]

    /// Creates the outcome of a point that produced no candidate.
    init(point: XcircuiteParameterSweepPoint, withoutCandidate status: XcircuiteParameterSweepPointStatus) {
        self.point = point
        self.status = status
        childRunID = nil
        childOperationID = nil
        candidateNetlistArtifact = nil
        designChangeArtifact = nil
        mutationPlanArtifact = nil
        commitExecutionArtifact = nil
        commitResult = nil
        revisionDiffArtifact = nil
        verificationEvidenceArtifact = nil
        verificationRejectionArtifact = nil
        verificationRuntimeArtifact = nil
        verificationRequestArtifact = nil
        diagnostics = []
    }

    /// Creates the outcome of an evaluated point.
    init(
        point: XcircuiteParameterSweepPoint,
        status: XcircuiteParameterSweepPointStatus,
        childOperationID: DesignDatabaseOperationID,
        candidate: XcircuiteCircuitCandidate,
        verification: XcircuiteCircuitCandidateVerificationOutcome?,
        diagnostics: [FlowDiagnostic]
    ) {
        self.point = point
        self.status = status
        childRunID = candidate.designChange.runID
        self.childOperationID = childOperationID
        candidateNetlistArtifact = candidate.netlistArtifact
        designChangeArtifact = candidate.designChangeArtifact
        mutationPlanArtifact = candidate.mutationArtifacts.mutationPlan
        commitExecutionArtifact = candidate.mutationArtifacts.commitExecution
        commitResult = candidate.mutationExecution.commitExecution.commitResult
        revisionDiffArtifact = candidate.mutationArtifacts.revisionDiff
        switch verification {
        case .accepted(let accepted):
            verificationEvidenceArtifact = accepted.evidenceArtifact
            verificationRejectionArtifact = nil
            verificationRuntimeArtifact = accepted.boundRuntimeSpecArtifact
            verificationRequestArtifact = accepted.flowRequestArtifact
        case .rejected(let rejection):
            verificationEvidenceArtifact = nil
            verificationRejectionArtifact = rejection.rejectionArtifact
            verificationRuntimeArtifact = rejection.boundRuntimeSpecArtifact
            verificationRequestArtifact = rejection.flowRequestArtifact
        case nil:
            verificationEvidenceArtifact = nil
            verificationRejectionArtifact = nil
            verificationRuntimeArtifact = nil
            verificationRequestArtifact = nil
        }
        self.diagnostics = diagnostics
    }
}
