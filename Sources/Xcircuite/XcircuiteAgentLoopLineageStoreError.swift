public enum XcircuiteAgentLoopLineageStoreError:
    Error,
    Sendable,
    Equatable
{
    case projectRootMismatch(expected: String, actual: String)
    case lineageInputsNotRetained([String])
    case persistenceFailed(String)
}
