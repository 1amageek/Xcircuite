import DesignDatabaseCore
import DesignFlowKernel
import ReleaseCore

public struct XcircuiteAgentLoopLineage: Codable, Sendable, Hashable {
    public static let currentSchemaVersion = 8

    public struct Artifacts: Codable, Sendable, Hashable {
        public let source: FlowArtifactBinding
        public let dependencyGraph: FlowArtifactBinding
        public let dependencyResolutionEvidence: FlowArtifactBinding
        public let dependencyContentArtifacts: [FlowArtifactBinding]
        public let dependencyVerificationArtifacts: [FlowArtifactBinding]
        public let planningProblem: FlowArtifactBinding
        public let candidatePlan: FlowArtifactBinding
        public let mutationPlan: FlowArtifactBinding
        public let commitExecution: FlowArtifactBinding
        public let revisionDiff: FlowArtifactBinding
        public let importStageEvidence: FlowArtifactBinding?
        public let importStageResult: FlowArtifactBinding?
        public let importStageArtifacts: [FlowArtifactBinding]
        public let verificationEvidence: FlowArtifactBinding
        public let promotionDecision: FlowArtifactBinding
        public let promotionAuthorization: FlowArtifactBinding
        /// Human decisions authorizing candidate promotion from exact
        /// verification evidence.
        public let approvalArtifacts: [FlowArtifactBinding]
        /// Human decisions authorizing release from an exact signoff bundle.
        public let releaseApprovalArtifacts: [FlowArtifactBinding]
        /// One retained availability binding per unique result or raw-evidence
        /// content identity referenced by `verificationEvidence`.
        public let verificationArtifacts: [FlowArtifactBinding]
        public let qualificationRecords: [FlowArtifactBinding]
        public let qualificationEvidenceArtifacts: [FlowArtifactBinding]
        public let promotionRecord: FlowArtifactBinding
        public let releaseBundle: FlowArtifactBinding

        public init(
            source: FlowArtifactBinding,
            dependencyGraph: FlowArtifactBinding,
            dependencyResolutionEvidence: FlowArtifactBinding,
            dependencyContentArtifacts: [FlowArtifactBinding],
            dependencyVerificationArtifacts: [FlowArtifactBinding],
            planningProblem: FlowArtifactBinding,
            candidatePlan: FlowArtifactBinding,
            mutationPlan: FlowArtifactBinding,
            commitExecution: FlowArtifactBinding,
            revisionDiff: FlowArtifactBinding,
            importStageEvidence: FlowArtifactBinding? = nil,
            importStageResult: FlowArtifactBinding? = nil,
            importStageArtifacts: [FlowArtifactBinding] = [],
            verificationEvidence: FlowArtifactBinding,
            promotionDecision: FlowArtifactBinding,
            promotionAuthorization: FlowArtifactBinding,
            approvalArtifacts: [FlowArtifactBinding],
            releaseApprovalArtifacts: [FlowArtifactBinding],
            verificationArtifacts: [FlowArtifactBinding],
            qualificationRecords: [FlowArtifactBinding],
            qualificationEvidenceArtifacts: [FlowArtifactBinding],
            promotionRecord: FlowArtifactBinding,
            releaseBundle: FlowArtifactBinding
        ) {
            self.source = source
            self.dependencyGraph = dependencyGraph
            self.dependencyResolutionEvidence = dependencyResolutionEvidence
            self.dependencyContentArtifacts = dependencyContentArtifacts
            self.dependencyVerificationArtifacts = dependencyVerificationArtifacts
            self.planningProblem = planningProblem
            self.candidatePlan = candidatePlan
            self.mutationPlan = mutationPlan
            self.commitExecution = commitExecution
            self.revisionDiff = revisionDiff
            self.importStageEvidence = importStageEvidence
            self.importStageResult = importStageResult
            self.importStageArtifacts = importStageArtifacts
            self.verificationEvidence = verificationEvidence
            self.promotionDecision = promotionDecision
            self.promotionAuthorization = promotionAuthorization
            self.approvalArtifacts = approvalArtifacts
            self.releaseApprovalArtifacts = releaseApprovalArtifacts
            self.verificationArtifacts = verificationArtifacts
            self.qualificationRecords = qualificationRecords
            self.qualificationEvidenceArtifacts = qualificationEvidenceArtifacts
            self.promotionRecord = promotionRecord
            self.releaseBundle = releaseBundle
        }

        public var all: [FlowArtifactBinding] {
            [
                source,
                dependencyGraph,
                dependencyResolutionEvidence,
                planningProblem,
                candidatePlan,
                mutationPlan,
                commitExecution,
                revisionDiff,
            ]
                + [importStageEvidence, importStageResult].compactMap { $0 }
                + importStageArtifacts
                + [
                verificationEvidence,
                promotionDecision,
                promotionAuthorization,
            ]
                + dependencyContentArtifacts
                + dependencyVerificationArtifacts
                + approvalArtifacts
                + releaseApprovalArtifacts
                + verificationArtifacts
                + qualificationRecords
                + qualificationEvidenceArtifacts
                + [promotionRecord, releaseBundle]
        }
    }

    public let schemaVersion: Int
    public let lineageID: String
    public let runID: String
    public let dependencyGraph: ResolvedDesignDependencyGraph
    public let dependencyResolutionEvidence: DesignDependencyResolutionEvidence
    public let planningProblem: XcircuiteCircuitPlanningProblem
    public let candidatePlan: XcircuiteCandidatePlan
    public let operationRegistration: XcircuiteOperationRegistration
    public let mutationPlan: DesignMutationPlan
    public let commitExecution: XcircuiteCandidateCommitExecution
    public let revisionDiff: DesignRevisionDiff
    public let importStageResult: XcircuiteRetainedImportStageResult?
    public let verificationEvidence: FlowCandidateEvidenceBinding
    public let promotionDecision: FlowCandidatePromotionDecision
    public let promotionAuthorization: FlowCandidatePromotionAuthorization
    public let promotionRecord: XcircuiteCandidatePromotionRecord
    public let releaseBundle: ReleaseExactBundle
    public let artifacts: Artifacts

    public init(
        lineageID: String,
        runID: String,
        dependencyGraph: ResolvedDesignDependencyGraph,
        dependencyResolutionEvidence: DesignDependencyResolutionEvidence,
        planningProblem: XcircuiteCircuitPlanningProblem,
        candidatePlan: XcircuiteCandidatePlan,
        operationRegistration: XcircuiteOperationRegistration,
        mutationPlan: DesignMutationPlan,
        commitExecution: XcircuiteCandidateCommitExecution,
        revisionDiff: DesignRevisionDiff,
        importStageResult: XcircuiteRetainedImportStageResult? = nil,
        verificationEvidence: FlowCandidateEvidenceBinding,
        promotionDecision: FlowCandidatePromotionDecision,
        promotionAuthorization: FlowCandidatePromotionAuthorization,
        promotionRecord: XcircuiteCandidatePromotionRecord,
        releaseBundle: ReleaseExactBundle,
        artifacts: Artifacts
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.lineageID = lineageID
        self.runID = runID
        self.dependencyGraph = dependencyGraph
        self.dependencyResolutionEvidence = dependencyResolutionEvidence
        self.planningProblem = planningProblem
        self.candidatePlan = candidatePlan
        self.operationRegistration = operationRegistration
        self.mutationPlan = mutationPlan
        self.commitExecution = commitExecution
        self.revisionDiff = revisionDiff
        self.importStageResult = importStageResult
        self.verificationEvidence = verificationEvidence
        self.promotionDecision = promotionDecision
        self.promotionAuthorization = promotionAuthorization
        self.promotionRecord = promotionRecord
        self.releaseBundle = releaseBundle
        self.artifacts = artifacts
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case lineageID
        case runID
        case dependencyGraph
        case dependencyResolutionEvidence
        case planningProblem
        case candidatePlan
        case operationRegistration
        case mutationPlan
        case commitExecution
        case revisionDiff
        case importStageResult
        case verificationEvidence
        case promotionDecision
        case promotionAuthorization
        case promotionRecord
        case releaseBundle
        case artifacts
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Unsupported agent loop lineage schema version \(schemaVersion)."
            )
        }
        self.schemaVersion = schemaVersion
        lineageID = try container.decode(String.self, forKey: .lineageID)
        runID = try container.decode(String.self, forKey: .runID)
        dependencyGraph = try container.decode(
            ResolvedDesignDependencyGraph.self,
            forKey: .dependencyGraph
        )
        dependencyResolutionEvidence = try container.decode(
            DesignDependencyResolutionEvidence.self,
            forKey: .dependencyResolutionEvidence
        )
        planningProblem = try container.decode(
            XcircuiteCircuitPlanningProblem.self,
            forKey: .planningProblem
        )
        candidatePlan = try container.decode(
            XcircuiteCandidatePlan.self,
            forKey: .candidatePlan
        )
        operationRegistration = try container.decode(
            XcircuiteOperationRegistration.self,
            forKey: .operationRegistration
        )
        mutationPlan = try container.decode(
            DesignMutationPlan.self,
            forKey: .mutationPlan
        )
        commitExecution = try container.decode(
            XcircuiteCandidateCommitExecution.self,
            forKey: .commitExecution
        )
        revisionDiff = try container.decode(
            DesignRevisionDiff.self,
            forKey: .revisionDiff
        )
        importStageResult = try container.decodeIfPresent(
            XcircuiteRetainedImportStageResult.self,
            forKey: .importStageResult
        )
        verificationEvidence = try container.decode(
            FlowCandidateEvidenceBinding.self,
            forKey: .verificationEvidence
        )
        promotionDecision = try container.decode(
            FlowCandidatePromotionDecision.self,
            forKey: .promotionDecision
        )
        promotionAuthorization = try container.decode(
            FlowCandidatePromotionAuthorization.self,
            forKey: .promotionAuthorization
        )
        promotionRecord = try container.decode(
            XcircuiteCandidatePromotionRecord.self,
            forKey: .promotionRecord
        )
        releaseBundle = try container.decode(
            ReleaseExactBundle.self,
            forKey: .releaseBundle
        )
        artifacts = try container.decode(Artifacts.self, forKey: .artifacts)
    }
}
