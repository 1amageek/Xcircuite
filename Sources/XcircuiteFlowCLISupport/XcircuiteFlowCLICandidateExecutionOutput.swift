import DesignFlowKernel
import Xcircuite

public struct XcircuiteFlowCLICandidateExecutionOutput:
    Codable,
    Sendable,
    Hashable
{
    public let actor: FlowRunActor
    public let execution: XcircuiteCandidateMutationExecution
    public let artifacts: XcircuiteCandidateMutationExecutionArtifacts

    public init(
        actor: FlowRunActor,
        execution: XcircuiteCandidateMutationExecution,
        artifacts: XcircuiteCandidateMutationExecutionArtifacts
    ) {
        self.actor = actor
        self.execution = execution
        self.artifacts = artifacts
    }
}
