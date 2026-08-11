import Foundation
import Xcircuite

public protocol XcircuiteFlowCLIDatabaseCreating: Sendable {
    func createDatabase(
        projectRoot: URL,
        _ request: XcircuiteDatabaseCreationRequest
    ) async throws -> XcircuiteDatabaseCreationExecution
}
