import CircuitDesignDatabaseSchema
import DesignDatabaseCore

public enum XcircuiteDatabaseNumericRepairCandidateError:
    Error,
    Sendable,
    Hashable
{
    case invalidIterationIndex(Int)
    case runIDMismatch(expected: String, actual: String)
    case databaseHandleMismatch
    case snapshotOpenFailed(String)
    case snapshotReadFailed(String)
    case snapshotCloseFailed(DesignSnapshotTermination)
    case snapshotReadAndCloseFailed(
        read: String,
        close: DesignSnapshotTermination
    )
    case baseCircuitUnavailable
    case sourceArtifactMismatch
    case primitiveMutationBudgetExceeded(maximum: UInt64, actual: UInt64)
    case artifactBudgetExceeded(kind: String, maximum: UInt64, actual: UInt64)
    case sourceReadFailed(String)
    case netlistPatchFailed(XcircuiteSPICENumericParameterPatchError)
    case structuralProjectionFailed(
        XcircuiteSPICEStructuralTopCellProjectionError
    )
    case circuitPatchFailed(CircuitDatabaseParameterPatchError)
    case circuitEncodingFailed(String)
    case operationUnavailable(XcircuiteOperationKey)
    case candidateActionUnavailable(XcircuiteOperationKey)
    case artifactPersistenceFailed(String)
    case actionProposalFailed(String)
    case candidatePlanBuildFailed(String)
    case candidatePlanPersistenceFailed(String)
    case candidateExecutionFailed(String)
    case executionPersistenceFailed(String)
}
