public enum XcircuiteDatabaseNumericRepairLoopIterationStatus:
    String,
    Sendable,
    Hashable,
    Codable
{
    case accepted
    case verificationRejected = "verification-rejected"
    case commitRejected = "commit-rejected"
    case outcomeUnknown = "outcome-unknown"
}
