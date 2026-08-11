import Foundation
import Xcircuite

extension XcircuiteFlowCLICommand {
    static func resolveDatabaseEditContext(
        arguments: [String],
        context: XcircuiteFlowCLIExecutionContext
    ) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var requestPath: URL?
        var pretty = false

        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(
                    filePath: try parser.requiredValue(after: argument)
                )
            case "--request":
                requestPath = URL(
                    filePath: try parser.requiredValue(after: argument)
                )
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return resolveDatabaseEditContextHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }

        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }
        guard let requestPath else {
            throw XcircuiteFlowCLIError.missingOption("--request")
        }
        guard let databaseHost = context.databaseHost else {
            throw XcircuiteFlowCLIError.databaseEditContextResolutionUnavailable
        }

        do {
            let request = try decodeJSONFile(
                XcircuiteFlowCLIDatabaseEditContextRequest.self,
                from: requestPath,
                option: "--request"
            )
            let workspaceStore = try XcircuiteWorkspaceStore(
                projectRoot: projectRoot
            )
            let manifest = try await workspaceStore.loadManifest()
            let session = try await databaseHost.openWorkspace(
                projectRoot: projectRoot,
                manifest: manifest
            )
            do {
                let resolved = try await session.resolveEditContext(
                    targetMountID: request.targetMountID,
                    baseRevision: request.baseRevision,
                    operationID: request.operationID,
                    editBudget: request.editBudget,
                    resolutionBudget: request.resolutionBudget,
                    resolvedAt: Date(
                        timeIntervalSince1970: request.resolvedAt
                            .secondsSinceUnixEpoch
                    )
                )
                try validate(resolved, matches: request)
                try await requireCleanEditContextSessionShutdown(session)
                return try encode(
                    XcircuiteFlowCLIDatabaseEditContextOutput(
                        context: resolved
                    ),
                    pretty: pretty
                )
            } catch {
                let termination = await session.shutdown()
                if case .cleanupFailed(let providerProfileIDs) = termination {
                    throw XcircuiteFlowCLIError
                        .databaseEditContextResolutionAndCleanupFailed(
                            resolution: String(describing: error),
                            providerProfileIDs: providerProfileIDs
                                .map(\.diagnosticDescription)
                                .sorted()
                        )
                }
                throw error
            }
        } catch let error as XcircuiteFlowCLIError {
            throw error
        } catch {
            throw XcircuiteFlowCLIError.databaseEditContextResolutionFailed(
                String(describing: error)
            )
        }
    }

    private static func validate(
        _ context: XcircuiteResolvedDesignEditContext,
        matches request: XcircuiteFlowCLIDatabaseEditContextRequest
    ) throws {
        guard context.dependencyGraph.rootRevision == request.baseRevision,
              context.resolutionEvidence.targetMountID
                == request.targetMountID,
              context.resolutionEvidence.budget == request.resolutionBudget,
              context.resolutionEvidence.provenance.startedAt
                == request.resolvedAt,
              context.resolutionEvidence.provenance.completedAt
                == request.resolvedAt,
              context.editScope.targetMountID == request.targetMountID,
              context.editScope.databaseID == request.baseRevision.databaseID,
              context.editScope.baseRevision == request.baseRevision,
              context.editScope.operationID == request.operationID,
              context.editScope.budget == request.editBudget else {
            throw XcircuiteFlowCLIError.databaseEditContextResolutionFailed(
                "The workspace returned an edit context outside the exact request scope."
            )
        }
    }

    private static func requireCleanEditContextSessionShutdown(
        _ session: XcircuiteWorkspaceSession
    ) async throws {
        switch await session.shutdown() {
        case .closed, .alreadyClosed:
            return
        case .cleanupFailed(let providerProfileIDs):
            throw XcircuiteFlowCLIError.databaseWorkspaceCleanupFailed(
                providerProfileIDs.map(\.diagnosticDescription).sorted()
            )
        }
    }
}
