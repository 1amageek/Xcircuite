import ReleaseCore

public enum XcircuiteReleaseExactBundleStoreError:
    Error,
    Sendable,
    Equatable
{
    case invalidBundle(ReleaseExactBundleValidationError)
    case invalidRunID
    case persistenceFailed(String)
}
