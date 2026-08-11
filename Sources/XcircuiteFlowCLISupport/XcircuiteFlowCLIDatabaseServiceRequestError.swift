public enum XcircuiteFlowCLIDatabaseServiceRequestError:
    Error,
    Sendable,
    Equatable
{
    case invalidConfiguration(String)
}
