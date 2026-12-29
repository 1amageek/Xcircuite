/// The rule, chosen by the author, that decides when a sweep is complete.
public enum XcircuiteParameterSweepCompletionRule: String, Codable, Sendable, Hashable {
    /// Evaluates every point.
    case runAll = "run-all"
    /// Stops after the first point that passes all of its verification requirements.
    case stopAfterFirstPass = "stop-after-first-pass"
}
