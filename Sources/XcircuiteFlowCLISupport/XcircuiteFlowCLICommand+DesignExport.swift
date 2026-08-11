import DesignDatabaseCore
import Foundation
import Xcircuite

extension XcircuiteFlowCLICommand {
    static func exportDatabaseRevision(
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
                return exportDatabaseRevisionHelpText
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
            throw XcircuiteFlowCLIError.databaseExportUnavailable
        }

        do {
            let request = try decodeJSONFile(
                XcircuiteFlowCLIDesignExportRequest.self,
                from: requestPath,
                option: "--request"
            )
            let registry: XcircuiteDesignExportRegistry
            if let injected = context.designExportRegistry {
                registry = injected
            } else {
                registry = try XcircuiteDesignExportRegistry.canonical()
            }
            let exporter = try registry.exporter(for: request.exporterKey)
            let workspaceStore = try XcircuiteWorkspaceStore(
                projectRoot: projectRoot
            )
            _ = try await workspaceStore.loadRunManifest(runID: request.runID)
            let manifest = try await workspaceStore.loadManifest()
            let session = try await databaseHost.openWorkspace(
                projectRoot: projectRoot,
                manifest: manifest
            )
            let product: XcircuiteDesignExportProduct
            do {
                let handle = try await session.handle(
                    for: request.targetMountID
                )
                guard handle.authorizationGrants.contains(.read) else {
                    throw XcircuiteFlowCLIError.databaseExportFailed(
                        "The mounted handle does not grant read access."
                    )
                }
                guard handle.databaseID == request.revision.databaseID else {
                    throw XcircuiteFlowCLIError.databaseExportFailed(
                        "The exact revision belongs to another database."
                    )
                }
                let snapshot = try await handle.openSnapshot(
                    at: request.revision
                )
                do {
                    guard snapshot.revision == request.revision else {
                        throw XcircuiteFlowCLIError.databaseExportFailed(
                            "The provider opened another revision."
                        )
                    }
                    product = try await exporter.export(
                        snapshot: snapshot,
                        budget: request.budget
                    )
                    guard product.exporterKey == exporter.exporterKey,
                          product.documentSchemaID
                            == exporter.documentSchemaID,
                          product.revision == request.revision else {
                        throw XcircuiteFlowCLIError.databaseExportFailed(
                            "The exporter returned a product outside its exact registration or revision."
                        )
                    }
                    _ = await snapshot.close()
                } catch {
                    _ = await snapshot.close()
                    throw error
                }
                try await requireCleanExportSessionShutdown(session)
            } catch {
                let termination = await session.shutdown()
                if case .cleanupFailed(let providerProfileIDs) = termination {
                    throw XcircuiteFlowCLIError.databaseExportAndCleanupFailed(
                        export: String(describing: error),
                        providerProfileIDs: providerProfileIDs
                            .map(\.diagnosticDescription)
                            .sorted()
                    )
                }
                throw error
            }
            let retained = try await XcircuiteDesignExportStore(
                workspaceStore: workspaceStore
            ).persist(product, runID: request.runID)
            return try encode(
                XcircuiteFlowCLIDesignExportOutput(
                    runID: request.runID,
                    targetMountID: request.targetMountID,
                    export: retained
                ),
                pretty: pretty
            )
        } catch let error as XcircuiteFlowCLIError {
            throw error
        } catch {
            throw XcircuiteFlowCLIError.databaseExportFailed(
                String(describing: error)
            )
        }
    }

    private static func requireCleanExportSessionShutdown(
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
