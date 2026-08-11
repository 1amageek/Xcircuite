import DesignFlowKernel

public struct XcircuiteDatabaseNumericRepairLoopRequest:
    Sendable,
    Hashable
{
    public let planningProblem: XcircuiteCircuitPlanningProblem
    public let sourceNetlistArtifact: FlowArtifactBinding
    public let editScope: XcircuiteDesignEditScope
    public let runtimeSpec: XcircuiteFlowRuntimeSpec
    public let workspaceID: FlowWorkspaceID
    public let actor: FlowRunActor
    public let candidateStrategy: String
    public let maximumCandidateCount: Int
    public let maximumIterationCount: Int
    public let maximumVerificationArtifactByteCount: UInt64

    public init(
        planningProblem: XcircuiteCircuitPlanningProblem,
        sourceNetlistArtifact: FlowArtifactBinding,
        editScope: XcircuiteDesignEditScope,
        runtimeSpec: XcircuiteFlowRuntimeSpec,
        workspaceID: FlowWorkspaceID,
        actor: FlowRunActor,
        candidateStrategy: String = "adaptive-bounded-refinement",
        maximumCandidateCount: Int = 9,
        maximumIterationCount: Int = 5,
        maximumVerificationArtifactByteCount: UInt64 = 16 * 1_024 * 1_024
    ) {
        self.planningProblem = planningProblem
        self.sourceNetlistArtifact = sourceNetlistArtifact
        self.editScope = editScope
        self.runtimeSpec = runtimeSpec
        self.workspaceID = workspaceID
        self.actor = actor
        self.candidateStrategy = candidateStrategy
        self.maximumCandidateCount = maximumCandidateCount
        self.maximumIterationCount = maximumIterationCount
        self.maximumVerificationArtifactByteCount = maximumVerificationArtifactByteCount
    }
}
