public enum XcircuiteVerificationEvidenceStoreError:
    Error,
    Sendable,
    Equatable
{
    case invalidEvidence(String)
    case persistenceFailed(String)
}
