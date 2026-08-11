import Foundation
import Xcircuite

public struct XcircuiteFlowCLIWorkspaceRuntimeHost:
    XcircuiteFlowCLIDatabaseCreating,
    XcircuiteFlowCLIDatabaseHosting,
    Sendable
{
    private let projectRoot: URL
    private let runtime: XcircuiteWorkspaceRuntime

    public init(
        projectRoot: URL,
        runtime: XcircuiteWorkspaceRuntime
    ) {
        self.projectRoot = projectRoot.standardizedFileURL
        self.runtime = runtime
    }

    public func createDatabase(
        projectRoot: URL,
        _ request: XcircuiteDatabaseCreationRequest
    ) async throws -> XcircuiteDatabaseCreationExecution {
        try requireExpectedProjectRoot(projectRoot)
        return try await runtime.createDatabase(request)
    }

    public func openWorkspace(
        projectRoot: URL,
        manifest: XcircuiteProjectManifest
    ) async throws -> XcircuiteWorkspaceSession {
        try requireExpectedProjectRoot(projectRoot)
        return try await runtime.open(manifest: manifest)
    }

    private func requireExpectedProjectRoot(_ actual: URL) throws {
        let standardizedActual = actual.standardizedFileURL
        guard standardizedActual == projectRoot else {
            throw XcircuiteFlowCLIWorkspaceRuntimeHostError
                .projectRootMismatch(
                    expected: projectRoot,
                    actual: standardizedActual
                )
        }
    }
}
