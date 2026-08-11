import Foundation
import Xcircuite

public protocol XcircuiteFlowCLIDatabaseHosting: Sendable {
    func openWorkspace(
        projectRoot: URL,
        manifest: XcircuiteProjectManifest
    ) async throws -> XcircuiteWorkspaceSession
}
