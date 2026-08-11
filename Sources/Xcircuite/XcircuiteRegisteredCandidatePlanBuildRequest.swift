import DesignFlowKernel

public struct XcircuiteRegisteredCandidatePlanBuildRequest:
    Sendable,
    Hashable
{
    public let planID: String
    public let planningProblem: XcircuiteCircuitPlanningProblem
    public let planningProblemArtifact: FlowArtifactBinding
    public let selectedActionID: String
    public let mutationInputArtifact: FlowArtifactBinding
    public let editScope: XcircuiteDesignEditScope

    public init(
        planID: String,
        planningProblem: XcircuiteCircuitPlanningProblem,
        planningProblemArtifact: FlowArtifactBinding,
        selectedActionID: String,
        mutationInputArtifact: FlowArtifactBinding,
        editScope: XcircuiteDesignEditScope
    ) {
        self.planID = planID
        self.planningProblem = planningProblem
        self.planningProblemArtifact = planningProblemArtifact
        self.selectedActionID = selectedActionID
        self.mutationInputArtifact = mutationInputArtifact
        self.editScope = editScope
    }
}
