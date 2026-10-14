import Foundation
import Xcircuite

extension XcircuiteFlowCLICommand {
    static func withProfileRuntime<Value: Sendable>(spec: XcircuiteFlowRuntimeSpec, projectRoot: URL,
        context: XcircuiteFlowCLIExecutionContext,
        operation: (XcircuiteFlowRuntime) async throws -> Value) async throws -> Value {
        let hasProfile = spec.executors.contains { executor in
            switch executor { case .profileSimulation, .profileSTA, .releaseAuthorization: true; default: false }
        }
        let session: XcircuiteWorkspaceSession?
        if hasProfile, let host = context.databaseHost {
            let manifest = try await XcircuiteWorkspaceStore(projectRoot: projectRoot).loadManifest()
            session = try await host.openWorkspace(projectRoot: projectRoot, manifest: manifest)
        } else { session = nil }
        let result: Value
        do {
            let runtime = try await spec.makeRuntime(projectRoot: projectRoot, workspaceSession: session)
            result = try await operation(runtime)
        } catch {
            if let session, case .cleanupFailed(let failures) = await session.shutdown() {
                if let pending = error as? XcircuitePendingProcessCleanupError {
                    throw XcircuitePendingProcessCleanupError(failures: pending.failures,
                        secondaryIssues: pending.secondaryIssues + failures.map(\.diagnosticDescription))
                }
                throw XcircuiteFlowCLIError.databaseHostCleanupFailed(primary: String(describing: error),
                    cleanup: failures.map(\.diagnosticDescription).sorted().joined(separator: ", "))
            }
            throw error
        }
        if let session, case .cleanupFailed(let failures) = await session.shutdown() {
            throw XcircuiteFlowCLIError.databaseHostCleanupFailed(primary: nil,
                cleanup: failures.map(\.diagnosticDescription).sorted().joined(separator: ", "))
        }
        return result
    }
}
