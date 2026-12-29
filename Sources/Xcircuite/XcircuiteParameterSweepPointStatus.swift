/// The recorded result of one requested point.
public enum XcircuiteParameterSweepPointStatus: String, Codable, Sendable, Hashable {
    /// The candidate passed every verification requirement.
    case passed
    /// The candidate was committed and failed a verification requirement.
    case verificationRejected = "verification-rejected"
    /// The database rejected the candidate commit.
    case commitRejected = "commit-rejected"
    /// The database could not confirm whether the candidate was committed.
    case unresolved
    /// The point equals the base revision, so no candidate exists.
    case unchanged
    /// The completion rule or an unresolved commit ended the sweep before this point.
    case notRun = "not-run"
}
