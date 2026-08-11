public enum XcircuiteDatabaseCreationExecution:
    Sendable,
    Hashable,
    Codable
{
    case created(XcircuiteCreatedDatabase)
    case outcomeUnknown(XcircuiteDatabaseCreationUnknown)
}
