import DesignFlowKernel
import ReleaseCore

/// Exact outputs from the owners participating in one agent-operated design loop.
///
/// This value does not execute any step. It only supplies the already-issued
/// values and immutable artifact bindings required to assemble one lineage.
public struct XcircuiteAgentLoopLineageAssemblyInput: Sendable, Hashable {
    public let lineageID: String
    public let resolvedEditContext: XcircuiteResolvedDesignEditContext
    public let dependencyArtifacts: XcircuiteWorkspaceDependencyArtifacts
    public let dependencyContentArtifacts: [FlowArtifactBinding]
    public let dependencyVerificationArtifacts: [FlowArtifactBinding]
    public let planningProblem: XcircuiteCircuitPlanningProblem
    public let planningProblemArtifact: FlowArtifactBinding
    public let candidatePlan: XcircuiteCandidatePlan
    public let candidatePlanArtifact: FlowArtifactBinding
    public let candidateMutation: XcircuiteCandidateMutationExecution
    public let candidateMutationArtifacts: XcircuiteCandidateMutationExecutionArtifacts
    public let verificationEvidence: FlowCandidateEvidenceBinding
    public let verificationEvidenceArtifact: FlowArtifactBinding
    public let promotionDecision: FlowCandidatePromotionDecision
    public let promotionAuthorization: FlowCandidatePromotionAuthorization
    public let promotionPolicyArtifacts: XcircuiteCandidatePromotionPolicyArtifacts
    public let approvalArtifacts: [FlowArtifactBinding]
    public let releaseApprovalArtifacts: [FlowArtifactBinding]
    /// One retained availability binding per unique result or raw-evidence
    /// content identity referenced by `verificationEvidence`.
    public let verificationArtifacts: [FlowArtifactBinding]
    public let qualificationRecords: [FlowArtifactBinding]
    public let qualificationEvidenceArtifacts: [FlowArtifactBinding]
    public let promotionExecution: XcircuiteCandidatePromotionExecution
    public let releaseBundle: ReleaseExactBundle
    public let releaseBundleArtifact: FlowArtifactBinding

    public init(
        lineageID: String,
        resolvedEditContext: XcircuiteResolvedDesignEditContext,
        dependencyArtifacts: XcircuiteWorkspaceDependencyArtifacts,
        dependencyContentArtifacts: [FlowArtifactBinding],
        dependencyVerificationArtifacts: [FlowArtifactBinding],
        planningProblem: XcircuiteCircuitPlanningProblem,
        planningProblemArtifact: FlowArtifactBinding,
        candidatePlan: XcircuiteCandidatePlan,
        candidatePlanArtifact: FlowArtifactBinding,
        candidateMutation: XcircuiteCandidateMutationExecution,
        candidateMutationArtifacts: XcircuiteCandidateMutationExecutionArtifacts,
        verificationEvidence: FlowCandidateEvidenceBinding,
        verificationEvidenceArtifact: FlowArtifactBinding,
        promotionDecision: FlowCandidatePromotionDecision,
        promotionAuthorization: FlowCandidatePromotionAuthorization,
        promotionPolicyArtifacts: XcircuiteCandidatePromotionPolicyArtifacts,
        approvalArtifacts: [FlowArtifactBinding],
        releaseApprovalArtifacts: [FlowArtifactBinding],
        verificationArtifacts: [FlowArtifactBinding],
        qualificationRecords: [FlowArtifactBinding],
        qualificationEvidenceArtifacts: [FlowArtifactBinding],
        promotionExecution: XcircuiteCandidatePromotionExecution,
        releaseBundle: ReleaseExactBundle,
        releaseBundleArtifact: FlowArtifactBinding
    ) {
        self.lineageID = lineageID
        self.resolvedEditContext = resolvedEditContext
        self.dependencyArtifacts = dependencyArtifacts
        self.dependencyContentArtifacts = dependencyContentArtifacts
        self.dependencyVerificationArtifacts = dependencyVerificationArtifacts
        self.planningProblem = planningProblem
        self.planningProblemArtifact = planningProblemArtifact
        self.candidatePlan = candidatePlan
        self.candidatePlanArtifact = candidatePlanArtifact
        self.candidateMutation = candidateMutation
        self.candidateMutationArtifacts = candidateMutationArtifacts
        self.verificationEvidence = verificationEvidence
        self.verificationEvidenceArtifact = verificationEvidenceArtifact
        self.promotionDecision = promotionDecision
        self.promotionAuthorization = promotionAuthorization
        self.promotionPolicyArtifacts = promotionPolicyArtifacts
        self.approvalArtifacts = approvalArtifacts
        self.releaseApprovalArtifacts = releaseApprovalArtifacts
        self.verificationArtifacts = verificationArtifacts
        self.qualificationRecords = qualificationRecords
        self.qualificationEvidenceArtifacts = qualificationEvidenceArtifacts
        self.promotionExecution = promotionExecution
        self.releaseBundle = releaseBundle
        self.releaseBundleArtifact = releaseBundleArtifact
    }
}
