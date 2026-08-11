public enum XcircuiteOperationRegistryError: Error, Sendable, Hashable {
    case duplicateRegistration(XcircuiteOperationKey)
    case duplicateStageFactory(XcircuiteOperationKey)
    case duplicateMutationHandler(XcircuiteOperationKey)
    case duplicateStageThenImportHandler(XcircuiteOperationKey)
    case stageRegistrationWithoutFactory(XcircuiteOperationKey)
    case mutationRegistrationWithoutHandler(XcircuiteOperationKey)
    case unsupportedGenericRegistrationKind(XcircuiteOperationRegistrationKind)
    case invalidHandlerVersion(String)
    case invalidHandlerIdentity(String)
    case invalidInputSchemaID(String)
    case missingTargetFacet(XcircuiteOperationKey)
    case invalidVerificationRequirement(
        operationKey: XcircuiteOperationKey,
        requirementID: String
    )
    case conflictingVerificationStageContract(stageID: String)
    case behavioralEvidenceWithoutRegistration(XcircuiteOperationKey)
    case behavioralEvidenceRegistrationMismatch(XcircuiteOperationKey)
    case duplicateBehavioralEvidence(XcircuiteOperationKey)
    case qualificationWithoutRegistration(XcircuiteOperationKey)
    case qualificationWithoutBehavioralEvidence(XcircuiteOperationKey)
    case qualificationRegistrationMismatch(XcircuiteOperationKey)
    case duplicateProductionQualification(XcircuiteOperationKey)
    case blockedOperationNotRegistered(XcircuiteOperationKey)
    case invalidBlockerReason(XcircuiteOperationKey)
    case duplicateBlocker(XcircuiteOperationKey)
}
