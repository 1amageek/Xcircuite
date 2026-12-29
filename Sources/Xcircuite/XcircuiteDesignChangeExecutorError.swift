import CircuiteFoundation
import DesignDatabaseCore

public enum XcircuiteCandidatePlanExecutorError: Error, Sendable, Equatable {
    case invalidPlan(XcircuiteCandidatePlanValidationError)
    case databaseHandleMismatch
    case mutationRegistrationUnavailable(XcircuiteOperationKey)
    case stageThenImportRegistrationUnavailable(XcircuiteOperationKey)
    case stageResultRequired(XcircuiteOperationKey)
    case unexpectedStageResult(expected: String, actual: String)
    case unsuccessfulStageResult(stageID: String)
    case compilerFailed(operation: XcircuiteOperationKey, reason: String)
    case baseSnapshotScopeMismatch(field: String)
    case revisionDiffBudgetUnavailable
    case revisionDiffFailed(
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest,
        candidateRevision: DesignRevisionReference,
        reason: DesignDatabaseError
    )
    case revisionDiffScopeMismatch(
        field: String,
        candidateRevision: DesignRevisionReference
    )
    case compiledPlanScopeMismatch(field: String)
    case compiledPlanExceedsEditBudget(field: String)
    case compiledPlanTargetsUnregisteredFacet
    case commitOutcomeScopeMismatch(field: String)
    case database(DesignDatabaseError)
    case reconciliationLostOperation
}
