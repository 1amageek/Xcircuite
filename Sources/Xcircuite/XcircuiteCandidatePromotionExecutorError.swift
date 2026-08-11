import CircuiteFoundation
import DesignDatabaseCore
import DesignFlowKernel

public enum XcircuiteCandidatePromotionExecutorError:
    Error,
    Sendable,
    Equatable
{
    case authorizationInvalid(FlowCandidatePromotionAuthorizationValidationError)
    case database(DesignDatabaseError)
    case resultMismatch(String)
    case reconciliationLostOperation(DesignDatabaseOperationReference)
    case ledgerPersistenceFailed(
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest,
        reason: String
    )
}
