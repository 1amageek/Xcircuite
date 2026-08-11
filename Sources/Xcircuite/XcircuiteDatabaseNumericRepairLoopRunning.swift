import DesignDatabaseCore

public protocol XcircuiteDatabaseNumericRepairLoopRunning: Sendable {
    func run(
        _ request: XcircuiteDatabaseNumericRepairLoopRequest,
        using database: any DesignDatabaseHandle
    ) async throws(XcircuiteDatabaseNumericRepairLoopError)
        -> XcircuiteDatabaseNumericRepairLoopResult
}
