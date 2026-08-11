public enum XcircuiteCandidateVerificationContextValidationError:
    Error, Sendable, Hashable {
    case unsupportedSchemaVersion(Int)
    case invalidIdentifier(field: String, value: String)
    case emptyEvidenceType
    case emptyInputDeclarations
    case duplicateInputDeclaration
    case duplicateInputArtifact(String)
    case stageArtifactReferencesCurrentStage(String)
    case stageArtifactMissingArtifactID(String)
    case stageArtifactSelectorInvalid(
        XcircuiteStageArtifactBindingSelectionError
    )
    case zeroArtifactBudget
    case artifactBudgetOverflow
    case artifactBudgetExceeded(actual: UInt64, maximum: UInt64)
    case outputLogicalIDsCollide(String)
}
