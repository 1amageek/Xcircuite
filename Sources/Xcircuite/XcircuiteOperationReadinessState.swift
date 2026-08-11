public enum XcircuiteOperationReadinessState:
    String,
    Codable,
    Sendable,
    Hashable
{
    case declared
    case registered
    case behaviorallyVerified
    case productionQualified
    case blocked

}
