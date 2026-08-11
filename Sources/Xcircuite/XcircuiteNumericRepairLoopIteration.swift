import Foundation
import CircuiteFoundation
import DesignFlowKernel

public struct XcircuiteNumericRepairLoopIteration: Codable, Sendable, Hashable {
    public var schemaVersion: Int
    public var iterationIndex: Int
    public var status: String
    public var candidateGenerationStrategy: String
    public var synthesisStrategy: String
    public var verificationMode: String
    public var candidateGenerationStatus: String
    public var selectedCandidateID: String?
    public var selectedCandidateRank: Int?
    public var skippedRejectedCandidateIDs: [String]
    public var planID: String?
    public var executionStatus: String?
    public var verificationStatus: String?
    public var accepted: Bool
    public var policyTrace: XcircuiteNumericRepairLoopPolicyTrace?
    public var parameterCandidatesArtifact: FlowArtifactBinding?
    public var searchTraceArtifact: FlowArtifactBinding?
    public var selectionTraceArtifact: FlowArtifactBinding?
    public var candidatePlanArtifact: FlowArtifactBinding?
    public var planExecutionArtifact: FlowArtifactBinding?
    public var designDiffArtifact: FlowArtifactBinding?
    public var producedArtifacts: [ArtifactReference]
    public var planVerificationArtifact: FlowArtifactBinding?
    public var rejectedPlansArtifact: FlowArtifactBinding?
    public var archivedArtifactRefs: [FlowArtifactBinding]
    public var diagnostics: [XcircuiteNumericRepairLoopDiagnostic]
    public var nextActions: [String]

    public init(
        schemaVersion: Int = 1,
        iterationIndex: Int,
        status: String,
        candidateGenerationStrategy: String,
        synthesisStrategy: String,
        verificationMode: String,
        candidateGenerationStatus: String,
        selectedCandidateID: String? = nil,
        selectedCandidateRank: Int? = nil,
        skippedRejectedCandidateIDs: [String] = [],
        planID: String? = nil,
        executionStatus: String? = nil,
        verificationStatus: String? = nil,
        accepted: Bool = false,
        policyTrace: XcircuiteNumericRepairLoopPolicyTrace? = nil,
        parameterCandidatesArtifact: FlowArtifactBinding? = nil,
        searchTraceArtifact: FlowArtifactBinding? = nil,
        selectionTraceArtifact: FlowArtifactBinding? = nil,
        candidatePlanArtifact: FlowArtifactBinding? = nil,
        planExecutionArtifact: FlowArtifactBinding? = nil,
        designDiffArtifact: FlowArtifactBinding? = nil,
        producedArtifacts: [ArtifactReference] = [],
        planVerificationArtifact: FlowArtifactBinding? = nil,
        rejectedPlansArtifact: FlowArtifactBinding? = nil,
        archivedArtifactRefs: [FlowArtifactBinding] = [],
        diagnostics: [XcircuiteNumericRepairLoopDiagnostic] = [],
        nextActions: [String] = []
    ) {
        self.schemaVersion = schemaVersion
        self.iterationIndex = iterationIndex
        self.status = status
        self.candidateGenerationStrategy = candidateGenerationStrategy
        self.synthesisStrategy = synthesisStrategy
        self.verificationMode = verificationMode
        self.candidateGenerationStatus = candidateGenerationStatus
        self.selectedCandidateID = selectedCandidateID
        self.selectedCandidateRank = selectedCandidateRank
        self.skippedRejectedCandidateIDs = skippedRejectedCandidateIDs
        self.planID = planID
        self.executionStatus = executionStatus
        self.verificationStatus = verificationStatus
        self.accepted = accepted
        self.policyTrace = policyTrace
        self.parameterCandidatesArtifact = parameterCandidatesArtifact
        self.searchTraceArtifact = searchTraceArtifact
        self.selectionTraceArtifact = selectionTraceArtifact
        self.candidatePlanArtifact = candidatePlanArtifact
        self.planExecutionArtifact = planExecutionArtifact
        self.designDiffArtifact = designDiffArtifact
        self.producedArtifacts = producedArtifacts
        self.planVerificationArtifact = planVerificationArtifact
        self.rejectedPlansArtifact = rejectedPlansArtifact
        self.archivedArtifactRefs = archivedArtifactRefs
        self.diagnostics = diagnostics
        self.nextActions = nextActions
    }
}
