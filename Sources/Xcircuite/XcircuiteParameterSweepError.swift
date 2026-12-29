/// A reason a sweep could not start or could not continue.
public enum XcircuiteParameterSweepError: Error, Sendable {
    case emptyPointList
    case emptyPointID(index: Int)
    case duplicatePointID(String)
    case emptyAuthorIdentifier
    case zeroVerificationArtifactBudget
    case databaseHandleMismatch
    case runtimeSpecInvalid(String)
    case baseRevisionUnavailable(XcircuiteCircuitCandidateError)
    case invalidPoint(pointID: String, error: XcircuiteCircuitCandidateError)
    case identityDerivationFailed(pointID: String, reason: String)
    case childRunAlreadyExists(String)
    case childRunInspectionFailed(runID: String, reason: String)
    case childRunCreationFailed(runID: String, reason: String)
    case childRunFinalizationFailed(runID: String, reason: String)
    case candidateExecutionFailed(pointID: String, error: XcircuiteCircuitCandidateError)
    case candidateExecutionAndFinalizationFailed(
        pointID: String,
        error: XcircuiteCircuitCandidateError,
        finalization: String
    )
    case verificationFailed(
        pointID: String,
        error: XcircuiteCircuitCandidateVerificationError
    )
    case verificationAndFinalizationFailed(
        pointID: String,
        error: XcircuiteCircuitCandidateVerificationError,
        finalization: String
    )
    case artifactPersistenceFailed(String)
}
