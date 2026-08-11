public enum XcircuiteDatabaseNumericRepairLoopStatus:
    String,
    Sendable,
    Hashable,
    Codable
{
    case accepted
    case exhausted
    case outcomeUnknown = "outcome-unknown"
}
