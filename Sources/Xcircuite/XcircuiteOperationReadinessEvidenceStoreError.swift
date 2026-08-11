public enum XcircuiteOperationReadinessEvidenceStoreError:
    Error,
    Sendable,
    Hashable
{
    case invalidRunID
    case runIdentifierMismatch(expected: String, actual: String)
    case missingExecutionEvidence
    case persistenceFailed(String)
}
