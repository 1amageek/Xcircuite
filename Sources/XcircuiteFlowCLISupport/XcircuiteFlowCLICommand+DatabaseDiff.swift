import DesignDatabaseCore
import Foundation
import Xcircuite

extension XcircuiteFlowCLICommand {
    static func diffDatabaseRevisions(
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
                return diffDatabaseRevisionsHelpText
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
            throw XcircuiteFlowCLIError.databaseDiffUnavailable
        }

        do {
            let request = try decodeJSONFile(
                XcircuiteFlowCLIDatabaseDiffRequest.self,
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
                let handle = try await session.handle(
                    for: request.targetMountID
                )
                guard handle.authorizationGrants.contains(.read) else {
                    throw XcircuiteFlowCLIError.databaseDiffFailed(
                        "The mounted handle does not grant read access."
                    )
                }
                guard handle.databaseID == request.diff.fromRevision.databaseID,
                      handle.databaseID == request.diff.toRevision.databaseID else {
                    throw XcircuiteFlowCLIError.databaseDiffFailed(
                        "Both exact revisions must belong to the mounted database."
                    )
                }
                let diff = try await handle.diff(request.diff)
                guard diff.fromRevision == request.diff.fromRevision,
                      diff.toRevision == request.diff.toRevision else {
                    throw XcircuiteFlowCLIError.databaseDiffFailed(
                        "The provider returned a diff for another revision pair."
                    )
                }
                try await requireCleanDiffSessionShutdown(session)
                return try encode(
                    XcircuiteFlowCLIDatabaseDiffOutput(
                        targetMountID: request.targetMountID,
                        diff: diff
                    ),
                    pretty: pretty
                )
            } catch {
                let termination = await session.shutdown()
                if case .cleanupFailed(let providerProfileIDs) = termination {
                    throw XcircuiteFlowCLIError.databaseDiffAndCleanupFailed(
                        diff: String(describing: error),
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
            throw XcircuiteFlowCLIError.databaseDiffFailed(
                String(describing: error)
            )
        }
    }

    private static func requireCleanDiffSessionShutdown(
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
