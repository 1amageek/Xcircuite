public enum XcircuiteDatabaseNumericRepairLoopError:
    Error,
    Sendable
{
    case invalidMaximumCandidateCount(Int)
    case invalidMaximumIterationCount(Int)
    case zeroVerificationArtifactBudget
    case databaseHandleMismatch
    case runtimeSpecInvalid(String)
    case candidateSelectionFailed(XcircuiteDatabaseNumericRepairCandidateError)
    case candidateGenerationProducedNoCandidates
    case identityDerivationFailed(iterationIndex: Int, reason: String)
    case childRunAlreadyExists(String)
    case childRunInspectionFailed(runID: String, reason: String)
    case childRunCreationFailed(runID: String, reason: String)
    case childRunFinalizationFailed(runID: String, reason: String)
    case editScopeCreationFailed(iterationIndex: Int, reason: String)
    case candidateExecutionFailed(
        iterationIndex: Int,
        error: XcircuiteDatabaseNumericRepairCandidateError
    )
    case candidateExecutionAndFinalizationFailed(
        iterationIndex: Int,
        error: XcircuiteDatabaseNumericRepairCandidateError,
        finalization: String
    )
    case verificationFailed(
        iterationIndex: Int,
        error: XcircuiteCircuitCandidateVerificationError
    )
    case verificationAndFinalizationFailed(
        iterationIndex: Int,
        error: XcircuiteCircuitCandidateVerificationError,
        finalization: String
    )
    case artifactPersistenceFailed(String)
}
