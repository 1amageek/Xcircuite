import CircuiteFoundation
import DesignFlowKernel

public struct XcircuiteSymbolicPlannerSolverFamilyBatchRun: Codable, Sendable, Hashable {
    public var schemaVersion: Int
    public var status: String
    public var runID: String
    public var comparisonID: String
    public var selectionPolicy: String
    public var candidateCount: Int
    public var passedCandidateCount: Int
    public var failedCandidateCount: Int
    public var candidates: [XcircuiteSymbolicPlannerSolverFamilyBatchCandidateResult]
    public var comparisonArtifact: FlowArtifactBinding
    public var promotionArtifact: FlowArtifactBinding?
    public var diagnostics: [XcircuiteSymbolicPlannerSolverDiagnostic]

    public init(
        schemaVersion: Int = 1,
        status: String,
        runID: String,
        comparisonID: String,
        selectionPolicy: String,
        candidateCount: Int,
        passedCandidateCount: Int,
        failedCandidateCount: Int,
        candidates: [XcircuiteSymbolicPlannerSolverFamilyBatchCandidateResult],
        comparisonArtifact: FlowArtifactBinding,
        promotionArtifact: FlowArtifactBinding?,
        diagnostics: [XcircuiteSymbolicPlannerSolverDiagnostic] = []
    ) {
        self.schemaVersion = schemaVersion
        self.status = status
        self.runID = runID
        self.comparisonID = comparisonID
        self.selectionPolicy = selectionPolicy
        self.candidateCount = candidateCount
        self.passedCandidateCount = passedCandidateCount
        self.failedCandidateCount = failedCandidateCount
        self.candidates = candidates
        self.comparisonArtifact = comparisonArtifact
        self.promotionArtifact = promotionArtifact
        self.diagnostics = diagnostics
    }
}
