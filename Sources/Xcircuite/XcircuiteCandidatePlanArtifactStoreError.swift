public enum XcircuiteCandidatePlanArtifactStoreError:
    Error,
    Sendable,
    Equatable
{
    case invalidPlan(XcircuiteCandidatePlanValidationError)
    case persistenceFailed(String)
}
