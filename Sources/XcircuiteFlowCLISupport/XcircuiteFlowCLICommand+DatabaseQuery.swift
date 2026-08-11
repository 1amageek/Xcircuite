import DesignDatabaseCore
import Foundation
import Xcircuite

extension XcircuiteFlowCLICommand {
    static func queryDatabaseSnapshot(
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
                return queryDatabaseSnapshotHelpText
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
            throw XcircuiteFlowCLIError.databaseQueryUnavailable
        }

        do {
            let request = try decodeJSONFile(
                XcircuiteFlowCLIDatabaseQueryRequest.self,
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
                    throw XcircuiteFlowCLIError.databaseQueryFailed(
                        "The mounted handle does not grant read access."
                    )
                }
                guard handle.databaseID == request.revision.databaseID else {
                    throw XcircuiteFlowCLIError.databaseQueryFailed(
                        "The exact revision belongs to another database."
                    )
                }
                let snapshot = try await handle.openSnapshot(
                    at: request.revision
                )
                do {
                    guard snapshot.revision == request.revision else {
                        throw XcircuiteFlowCLIError.databaseQueryFailed(
                            "The provider opened another revision."
                        )
                    }
                    let page = try await snapshot.query(request.query)
                    try DesignQueryPageValidator().validate(
                        page,
                        for: request.query,
                        expectedRevision: request.revision,
                        expectedDesignSchemaBundleDigest: snapshot
                            .designSchemaBundleDigest
                    )
                    _ = await snapshot.close()
                    try await requireCleanQuerySessionShutdown(session)
                    return try encode(
                        XcircuiteFlowCLIDatabaseQueryOutput(
                            targetMountID: request.targetMountID,
                            revision: request.revision,
                            page: page
                        ),
                        pretty: pretty
                    )
                } catch {
                    _ = await snapshot.close()
                    throw error
                }
            } catch {
                let termination = await session.shutdown()
                if case .cleanupFailed(let providerProfileIDs) = termination {
                    throw XcircuiteFlowCLIError.databaseQueryAndCleanupFailed(
                        query: String(describing: error),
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
            throw XcircuiteFlowCLIError.databaseQueryFailed(
                String(describing: error)
            )
        }
    }

    private static func requireCleanQuerySessionShutdown(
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
