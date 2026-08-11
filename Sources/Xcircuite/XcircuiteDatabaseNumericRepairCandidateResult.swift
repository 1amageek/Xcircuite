import CircuitDesignDatabaseSchema
import DesignFlowKernel

public struct XcircuiteDatabaseNumericRepairCandidateResult:
    Sendable,
    Hashable
{
    public let patchedState: CircuitDatabaseState
    public let parameterCandidateArtifact: FlowArtifactBinding
    public let patchedNetlistArtifact: FlowArtifactBinding
    public let lvsSchematicNetlistArtifact: FlowArtifactBinding
    public let lvsSchematicProjectionArtifact: FlowArtifactBinding
    public let lvsTopCell: String
    public let mutationInputArtifact: FlowArtifactBinding
    public let planningProblemArtifact: FlowArtifactBinding
    public let candidatePlan: XcircuiteCandidatePlan
    public let candidatePlanArtifact: FlowArtifactBinding
    public let mutationExecution: XcircuiteCandidateMutationExecution
    public let mutationArtifacts: XcircuiteCandidateMutationExecutionArtifacts

    public init(
        patchedState: CircuitDatabaseState,
        parameterCandidateArtifact: FlowArtifactBinding,
        patchedNetlistArtifact: FlowArtifactBinding,
        lvsSchematicNetlistArtifact: FlowArtifactBinding,
        lvsSchematicProjectionArtifact: FlowArtifactBinding,
        lvsTopCell: String,
        mutationInputArtifact: FlowArtifactBinding,
        planningProblemArtifact: FlowArtifactBinding,
        candidatePlan: XcircuiteCandidatePlan,
        candidatePlanArtifact: FlowArtifactBinding,
        mutationExecution: XcircuiteCandidateMutationExecution,
        mutationArtifacts: XcircuiteCandidateMutationExecutionArtifacts
    ) {
        self.patchedState = patchedState
        self.parameterCandidateArtifact = parameterCandidateArtifact
        self.patchedNetlistArtifact = patchedNetlistArtifact
        self.lvsSchematicNetlistArtifact = lvsSchematicNetlistArtifact
        self.lvsSchematicProjectionArtifact = lvsSchematicProjectionArtifact
        self.lvsTopCell = lvsTopCell
        self.mutationInputArtifact = mutationInputArtifact
        self.planningProblemArtifact = planningProblemArtifact
        self.candidatePlan = candidatePlan
        self.candidatePlanArtifact = candidatePlanArtifact
        self.mutationExecution = mutationExecution
        self.mutationArtifacts = mutationArtifacts
    }
}
