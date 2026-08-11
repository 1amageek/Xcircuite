public enum XcircuiteCandidateMutationExecutionStoreError:
    Error,
    Sendable,
    Equatable
{
    case invalidExecution(String)
    case persistenceFailed(String)
}
