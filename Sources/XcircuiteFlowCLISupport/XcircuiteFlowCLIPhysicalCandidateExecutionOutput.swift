import DesignFlowKernel
import Xcircuite

/// Physical terminal output separates a committed mutation from active protection.
public struct XcircuiteFlowCLIPhysicalCandidateExecutionOutput: Codable, Sendable {
    public enum ProtectionStatus: String, Codable, Sendable { case protected, unprotected }
    public let actor: FlowRunActor
    public let execution: XcircuiteCandidateMutationExecution
    public let artifacts: XcircuiteCandidateMutationExecutionArtifacts
    public let protectionStatus: ProtectionStatus
    public let retention: XcircuitePhysicalCandidateRetentionOutcome
    public let retentionArtifacts: XcircuitePhysicalCandidateRetentionArtifacts

    public init(actor: FlowRunActor, execution: XcircuiteCandidateMutationExecution,
        artifacts: XcircuiteCandidateMutationExecutionArtifacts,
        retention: XcircuitePhysicalCandidateRetentionOutcome,
        retentionArtifacts: XcircuitePhysicalCandidateRetentionArtifacts) {
        self.actor = actor; self.execution = execution; self.artifacts = artifacts
        self.retention = retention; self.retentionArtifacts = retentionArtifacts
        protectionStatus = retention.isProtected ? .protected : .unprotected
    }
}
