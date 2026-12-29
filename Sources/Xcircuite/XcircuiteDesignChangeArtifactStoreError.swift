import CircuiteFoundation

/// A reason a design change was not admitted or not retained.
public enum XcircuiteDesignChangeArtifactStoreError: Error, Sendable, Equatable {
    case invalidDocument(XcircuiteAuthoredJSONError)
    case runMismatch(expected: String, actual: String)
    case invalidChange(XcircuiteDesignChangeValidationError)
    /// An artifact named by the change is missing or altered.
    case artifactUnavailable(logicalID: String, issues: [ArtifactIntegrityIssue])
    /// The mutation input is not retained in the run named by the change.
    case mutationInputNotRetained(logicalID: String, runID: String)
    /// The mutation input is larger than the budget of the edit scope.
    case mutationInputOverBudget(maximumByteCount: UInt64, actualByteCount: UInt64)
    case persistenceFailed(String)
}
