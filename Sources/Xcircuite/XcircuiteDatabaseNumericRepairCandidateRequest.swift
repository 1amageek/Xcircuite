import DesignFlowKernel

public struct XcircuiteDatabaseNumericRepairCandidateRequest:
    Sendable,
    Hashable
{
    public let iterationIndex: Int
    public let planningProblem: XcircuiteCircuitPlanningProblem
    public let parameterCandidate: XcircuiteParameterCandidate
    public let editScope: XcircuiteDesignEditScope
    public let sourceNetlistArtifact: FlowArtifactBinding
    public let lvsTopCell: String
    public let actor: FlowRunActor

    public init(
        iterationIndex: Int,
        planningProblem: XcircuiteCircuitPlanningProblem,
        parameterCandidate: XcircuiteParameterCandidate,
        editScope: XcircuiteDesignEditScope,
        sourceNetlistArtifact: FlowArtifactBinding,
        lvsTopCell: String,
        actor: FlowRunActor
    ) {
        self.iterationIndex = iterationIndex
        self.planningProblem = planningProblem
        self.parameterCandidate = parameterCandidate
        self.editScope = editScope
        self.sourceNetlistArtifact = sourceNetlistArtifact
        self.lvsTopCell = lvsTopCell
        self.actor = actor
    }
}
