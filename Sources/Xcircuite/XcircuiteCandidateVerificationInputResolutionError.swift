import CircuiteFoundation
import DesignFlowKernel

public enum XcircuiteCandidateVerificationInputResolutionError:
    Error, Sendable, Hashable {
    case staticArtifactCount(artifactID: ArtifactID, count: Int)
    case executionContextInvalid(String)
    case stageResultMissing(String)
    case stageResultDidNotSucceed(stageID: String, status: FlowStageStatus)
    case stageArtifactSelectionFailed(
        XcircuiteStageArtifactBindingSelectionError
    )
    case artifactIntegrityFailed(
        artifactID: ArtifactID,
        issues: [String]
    )
    case artifactVerificationFailed(
        artifactID: ArtifactID,
        error: XcircuiteArtifactBindingVerificationError
    )
    case duplicateResolvedArtifact(ArtifactID)
    case artifactBudgetOverflow
    case artifactBudgetExceeded(actual: UInt64, maximum: UInt64)
}
