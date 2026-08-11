import DesignFlowKernel

/// Exact artifact bindings for one candidate mutation and its database outcome.
public struct XcircuiteCandidateMutationExecutionArtifacts:
    Codable,
    Sendable,
    Hashable
{
    public let mutationPlan: FlowArtifactBinding
    public let commitExecution: FlowArtifactBinding
    public let revisionDiff: FlowArtifactBinding?
    public let importStageEvidence: FlowArtifactBinding?
    public let importStageResult: FlowArtifactBinding?
    public let importStageArtifacts: [FlowArtifactBinding]

    public init(
        mutationPlan: FlowArtifactBinding,
        commitExecution: FlowArtifactBinding,
        revisionDiff: FlowArtifactBinding?,
        importStageEvidence: FlowArtifactBinding? = nil,
        importStageResult: FlowArtifactBinding? = nil,
        importStageArtifacts: [FlowArtifactBinding] = []
    ) {
        self.mutationPlan = mutationPlan
        self.commitExecution = commitExecution
        self.revisionDiff = revisionDiff
        self.importStageEvidence = importStageEvidence
        self.importStageResult = importStageResult
        self.importStageArtifacts = importStageArtifacts
    }
}
