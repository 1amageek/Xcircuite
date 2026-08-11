import CircuiteFoundation

public enum XcircuiteArtifactBindingVerificationError:
    Error, Sendable, Hashable {
    case zeroArtifactBudget
    case artifactBudgetExceeded(actual: UInt64, maximum: UInt64)
    case artifactReadFailed(String)
    case artifactSizeMismatch(expected: UInt64, actual: UInt64)
    case artifactDigestComputationFailed(String)
    case artifactDigestMismatch(expected: ContentDigest, actual: ContentDigest)
}
