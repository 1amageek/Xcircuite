public enum XcircuiteCircuitCandidateVerificationError:
    Error,
    Sendable
{
    case zeroArtifactBudget
    case candidateNotCommitted
    case verificationContractMismatch(expected: [String], actual: [String])
    case requiredExecutorMissing(String)
    case requiredExecutorAmbiguous(String)
    case requiredExecutorKindMismatch(String)
    case lvsTopCellMismatch(expected: String, actual: String)
    case runtimeSpecInvalid(String)
    case unsupportedDynamicInput(stageID: String, inputID: String)
    case inputResolutionFailed(stageID: String, inputID: String, reason: String)
    case stageInputBuildFailed(stageID: String, reason: String)
    case artifactPersistenceFailed(String)
    case runtimeCreationFailed(String)
    case dispatcherCreationFailed(String)
    case dispatchFailed(XcircuiteVerificationDispatcherError)
    case rejectedRunLoadFailed(String)
    case rejectedRunMismatch(expected: String, actual: String)
    case rejectedRunStatusMismatch(expected: String, actual: String)
    case evidencePersistenceFailed(XcircuiteVerificationEvidenceStoreError)
}
