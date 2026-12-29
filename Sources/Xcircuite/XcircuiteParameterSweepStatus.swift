/// The way a parameter sweep ended.
public enum XcircuiteParameterSweepStatus: String, Codable, Sendable, Hashable {
    /// Every requested point has an outcome.
    case completed
    /// The sweep stopped at the first passing point, as its author requested.
    case stoppedAfterFirstPass = "stopped-after-first-pass"
    /// The sweep stopped because the outcome of a commit is unknown.
    case unresolved
}
