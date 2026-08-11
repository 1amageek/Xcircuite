public enum XcircuiteCandidatePromotionPolicyArtifactStoreError:
    Error,
    Sendable,
    Equatable
{
    case invalidPolicyArtifact(String)
    case persistenceFailed(String)
}
