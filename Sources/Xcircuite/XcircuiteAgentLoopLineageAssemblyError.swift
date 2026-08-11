public enum XcircuiteAgentLoopLineageAssemblyError:
    Error,
    Sendable,
    Equatable
{
    case operationNotRegistered(XcircuiteOperationKey)
    case invalidLineage(XcircuiteAgentLoopLineageValidationError)
    case persistenceFailed(String)
}
