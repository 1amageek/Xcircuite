import DesignFlowKernel

public enum XcircuiteRetainedImportStageResultResolutionError:
    Error,
    Sendable,
    Equatable
{
    case invalidIdentity(String)
    case sourceRunNotTerminal(runID: String, status: FlowRunStatus)
    case retainedResultCount(stageID: String, count: Int)
    case retainedResultTooLarge(
        logicalID: String,
        actual: UInt64,
        maximum: UInt64
    )
    case referencedArtifactBudgetExceeded(actual: UInt64, maximum: UInt64)
    case referencedArtifactNotRetained(logicalID: String)
    case retainedResultLocationMismatch(stageID: String)
    case retainedResultReadFailed(logicalID: String, reason: String)
    case retainedResultDecodeFailed(logicalID: String, reason: String)
    case retainedResultIdentityMismatch(expected: String, actual: String)
    case retainedResultInvalid(String)
}
