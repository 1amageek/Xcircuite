public enum XcircuiteRegisteredCandidatePlanBuilderError:
    Error,
    Sendable,
    Equatable
{
    case emptyIdentity(field: String)
    case actionNotFound(String)
    case duplicateActionID(String)
    case operationNotExecutable(XcircuiteOperationKey)
    case candidateMutationRegistrationUnavailable(XcircuiteOperationKey)
    case actionVerificationContractMismatch(String)
    case duplicatePlanningReference(String)
    case conflictingPlanningReference(String)
    case mutationInputReferenceMissing(artifactID: String)
    case mutationInputReferenceNotRequired(referenceID: String)
    case mutationInputSchemaMismatch(expected: String, actual: String)
    case candidatePlanInvalid(XcircuiteCandidatePlanValidationError)
}
