import CircuitDesignDatabaseSchema
import DesignDatabaseCore

/// A reason exact parameter assignments could not become a circuit candidate.
public enum XcircuiteCircuitCandidateError: Error, Sendable, Equatable {
    case databaseHandleMismatch
    case snapshotOpenFailed(String)
    case snapshotReadFailed(String)
    case snapshotCloseFailed(DesignSnapshotTermination)
    case snapshotReadAndCloseFailed(read: String, close: DesignSnapshotTermination)
    case baseCircuitUnavailable
    case sourceArtifactMismatch
    case primitiveMutationBudgetExceeded(maximum: UInt64, actual: UInt64)
    case artifactBudgetExceeded(kind: String, maximum: UInt64, actual: UInt64)
    case sourceReadFailed(String)
    case netlistPatchFailed(XcircuiteSPICENumericParameterPatchError)
    case structuralProjectionFailed(XcircuiteSPICEStructuralTopCellProjectionError)
    case circuitPatchFailed(CircuitDatabaseParameterPatchError)
    case circuitEncodingFailed(String)
    case operationUnavailable(XcircuiteOperationKey)
    case operationKeyDerivationFailed(String)
    case artifactPersistenceFailed(String)
    case designChangePersistenceFailed(String)
    case designChangeExecutionFailed(XcircuiteDesignChangeExecutorError)
    case executionPersistenceFailed(String)
}
