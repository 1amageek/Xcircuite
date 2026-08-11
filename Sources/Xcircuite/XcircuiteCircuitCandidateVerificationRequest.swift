import DesignFlowKernel

public struct XcircuiteCircuitCandidateVerificationRequest:
    Sendable,
    Hashable
{
    public let candidate: XcircuiteDatabaseNumericRepairCandidateResult
    public let runtimeSpec: XcircuiteFlowRuntimeSpec
    public let workspaceID: FlowWorkspaceID
    public let actor: FlowRunActor
    public let maximumArtifactByteCount: UInt64
    public let allowExistingRun: Bool

    public init(
        candidate: XcircuiteDatabaseNumericRepairCandidateResult,
        runtimeSpec: XcircuiteFlowRuntimeSpec,
        workspaceID: FlowWorkspaceID,
        actor: FlowRunActor,
        maximumArtifactByteCount: UInt64 = 16 * 1_024 * 1_024,
        allowExistingRun: Bool = false
    ) {
        self.candidate = candidate
        self.runtimeSpec = runtimeSpec
        self.workspaceID = workspaceID
        self.actor = actor
        self.maximumArtifactByteCount = maximumArtifactByteCount
        self.allowExistingRun = allowExistingRun
    }
}
