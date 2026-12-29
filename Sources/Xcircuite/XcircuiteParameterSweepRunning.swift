import DesignDatabaseCore

/// Evaluates the points of a parameter sweep against one exact base revision.
public protocol XcircuiteParameterSweepRunning: Sendable {
    /// Evaluates `request` and records one outcome per requested point.
    func run(
        _ request: XcircuiteParameterSweepRequest,
        using database: any DesignDatabaseHandle
    ) async throws(XcircuiteParameterSweepError) -> XcircuiteParameterSweepResult
}
