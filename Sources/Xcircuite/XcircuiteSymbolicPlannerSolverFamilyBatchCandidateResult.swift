import CircuiteFoundation
import DesignFlowKernel

public struct XcircuiteSymbolicPlannerSolverFamilyBatchCandidateResult: Codable, Sendable, Hashable {
    public var candidateIndex: Int
    public var candidateID: String
    public var toolID: String
    public var validationStatus: String
    public var validationArtifact: FlowArtifactBinding
    public var solverPlanArtifact: FlowArtifactBinding?
    public var nativeCertificateArtifact: FlowArtifactBinding?
    public var diagnostics: [XcircuiteSymbolicPlannerSolverDiagnostic]

    public init(
        candidateIndex: Int,
        candidateID: String,
        toolID: String,
        validationStatus: String,
        validationArtifact: FlowArtifactBinding,
        solverPlanArtifact: FlowArtifactBinding?,
        nativeCertificateArtifact: FlowArtifactBinding? = nil,
        diagnostics: [XcircuiteSymbolicPlannerSolverDiagnostic] = []
    ) {
        self.candidateIndex = candidateIndex
        self.candidateID = candidateID
        self.toolID = toolID
        self.validationStatus = validationStatus
        self.validationArtifact = validationArtifact
        self.solverPlanArtifact = solverPlanArtifact
        self.nativeCertificateArtifact = nativeCertificateArtifact
        self.diagnostics = diagnostics
    }
}
