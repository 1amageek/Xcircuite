import CircuiteFoundation
import DesignFlowKernel

public enum XcircuiteVerificationDispatcherError: Error, Sendable, Hashable {
    case zeroArtifactBudget
    case commitArtifactVerificationFailed(
        XcircuiteArtifactBindingVerificationError
    )
    case commitArtifactDecodeFailed(String)
    case persistedCommitExecutionMismatch
    case candidateNotCommitted
    case runIDMismatch(expected: String, actual: String)
    case requirementMissingStageID(String)
    case requirementMissingCanonicalResultLogicalID(String)
    case requirementMissingAttestationLogicalID(String)
    case duplicateStageRequirement(String)
    case duplicateFlowStageDefinition(String)
    case requiredStageNotDeclared(String)
    case requiredStageNotRegistered(String)
    case ambiguousStageRegistration(String)
    case evidenceExtractorUnavailable(String)
    case requiredEvidenceTypeMismatch(
        stageID: String,
        expected: String,
        actual: String
    )
    case canonicalResultLogicalIDMismatch(
        stageID: String,
        expected: String,
        actual: String
    )
    case attestationLogicalIDMismatch(
        stageID: String,
        expected: String,
        actual: String
    )
    case duplicateStageInput(String)
    case unexpectedStageInput(String)
    case stageInputUnavailable(String)
    case stageContextArtifactInvalid(
        stageID: String,
        error: XcircuiteCandidateVerificationContextArtifactError
    )
    case stageContextValueMismatch(String)
    case stageContextRunIDMismatch(stageID: String, expected: String, actual: String)
    case stageContextReceiptMismatch(String)
    case stageContextEvidenceTypeMismatch(String)
    case stageContextOutputContractMismatch(String)
    case stageContextBudgetMismatch(stageID: String, expected: UInt64, actual: UInt64)
    case flowStageInputMismatch(String)
    case stageInputOrderingInvalid(
        XcircuiteCandidateVerificationInputOrderError
    )
    case stageInputResolutionFailed(
        stageID: String,
        error: XcircuiteCandidateVerificationInputResolutionError
    )
    case stageInputCandidateMismatch(
        stageID: String,
        expected: DesignRevisionReference,
        actual: DesignRevisionReference
    )
    case stageInputGraphMismatch(
        stageID: String,
        expected: ContentDigest,
        actual: ContentDigest
    )
    case emptyStageInput(String)
    case duplicateStageInputArtifact(stageID: String, artifactID: ArtifactID)
    case duplicateStageInputLogicalID(stageID: String, logicalID: String)
    case flowRuntimeFailed(String)
    case flowRunIDMismatch(expected: String, actual: String)
    case flowRunDidNotSucceed(FlowRunStatus)
    case duplicateStageResult(String)
    case requiredStageResultMissing(String)
    case requiredStageDidNotSucceed(stageID: String, status: FlowStageStatus)
    case evidenceExtractionFailed(
        stageID: String,
        error: XcircuiteCandidateStageEvidenceExtractionError
    )
    case evidenceBindingFailed(String)
}
