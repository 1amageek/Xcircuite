import DesignDatabaseCore
import Foundation
import Xcircuite

extension XcircuiteFlowCLICommand {
    static func retainDatabaseRevision(
        arguments: [String],
        context: XcircuiteFlowCLIExecutionContext
    ) async throws -> String {
        let options = try databaseRetentionOptions(
            arguments: arguments,
            helpText: retainDatabaseRevisionHelpText
        )
        if let help = options.help { return help }
        guard let projectRoot = options.projectRoot,
              let requestPath = options.requestPath else {
            throw XcircuiteFlowCLIError.usage
        }
        guard let databaseHost = context.databaseHost else {
            throw XcircuiteFlowCLIError.databaseRetentionUnavailable
        }
        do {
            let request = try decodeJSONFile(
                XcircuiteFlowCLIDatabaseRetentionRequest.self,
                from: requestPath,
                option: "--request"
            )
            return try await withRetentionSession(
                projectRoot: projectRoot,
                targetMountID: request.targetMountID,
                databaseHost: databaseHost
            ) { handle in
                guard request.retention.revision.databaseID
                        == handle.databaseID else {
                    throw XcircuiteFlowCLIError.databaseRetentionFailed(
                        "The exact retained revision does not belong to the mounted database."
                    )
                }
                let execution = try await XcircuiteRevisionRetentionExecutor(
                    handle: handle
                ).retain(request.retention)
                return try encode(
                    XcircuiteFlowCLIDatabaseRetentionExecutionOutput(
                        targetMountID: request.targetMountID,
                        execution: execution
                    ),
                    pretty: options.pretty
                )
            }
        } catch let error as XcircuiteFlowCLIError {
            throw error
        } catch {
            throw XcircuiteFlowCLIError.databaseRetentionFailed(
                String(describing: error)
            )
        }
    }

    static func releaseDatabaseRetention(
        arguments: [String],
        context: XcircuiteFlowCLIExecutionContext
    ) async throws -> String {
        let options = try databaseRetentionOptions(
            arguments: arguments,
            helpText: releaseDatabaseRetentionHelpText
        )
        if let help = options.help { return help }
        guard let projectRoot = options.projectRoot,
              let requestPath = options.requestPath else {
            throw XcircuiteFlowCLIError.usage
        }
        guard let databaseHost = context.databaseHost else {
            throw XcircuiteFlowCLIError.databaseRetentionUnavailable
        }
        do {
            let request = try decodeJSONFile(
                XcircuiteFlowCLIDatabaseRetentionReleaseRequest.self,
                from: requestPath,
                option: "--request"
            )
            return try await withRetentionSession(
                projectRoot: projectRoot,
                targetMountID: request.targetMountID,
                databaseHost: databaseHost
            ) { handle in
                guard request.release.expectedRevision.databaseID
                        == handle.databaseID else {
                    throw XcircuiteFlowCLIError.databaseRetentionFailed(
                        "The exact released revision does not belong to the mounted database."
                    )
                }
                let execution = try await XcircuiteRevisionRetentionExecutor(
                    handle: handle
                ).release(request.release)
                return try encode(
                    XcircuiteFlowCLIDatabaseRetentionExecutionOutput(
                        targetMountID: request.targetMountID,
                        execution: execution
                    ),
                    pretty: options.pretty
                )
            }
        } catch let error as XcircuiteFlowCLIError {
            throw error
        } catch {
            throw XcircuiteFlowCLIError.databaseRetentionFailed(
                String(describing: error)
            )
        }
    }

    static func inspectDatabaseRetention(
        arguments: [String],
        context: XcircuiteFlowCLIExecutionContext
    ) async throws -> String {
        let options = try databaseRetentionOptions(
            arguments: arguments,
            helpText: inspectDatabaseRetentionHelpText
        )
        if let help = options.help { return help }
        guard let projectRoot = options.projectRoot,
              let requestPath = options.requestPath else {
            throw XcircuiteFlowCLIError.usage
        }
        guard let databaseHost = context.databaseHost else {
            throw XcircuiteFlowCLIError.databaseRetentionUnavailable
        }
        do {
            let request = try decodeJSONFile(
                XcircuiteFlowCLIDatabaseRetentionStatusRequest.self,
                from: requestPath,
                option: "--request"
            )
            return try await withRetentionSession(
                projectRoot: projectRoot,
                targetMountID: request.targetMountID,
                databaseHost: databaseHost
            ) { handle in
                let status = try await XcircuiteRevisionRetentionExecutor(
                    handle: handle
                ).inspectStatus(
                    operation: request.operation,
                    requestDigest: request.requestDigest
                )
                return try encode(
                    XcircuiteFlowCLIDatabaseRetentionStatusOutput(
                        targetMountID: request.targetMountID,
                        status: status
                    ),
                    pretty: options.pretty
                )
            }
        } catch let error as XcircuiteFlowCLIError {
            throw error
        } catch {
            throw XcircuiteFlowCLIError.databaseRetentionFailed(
                String(describing: error)
            )
        }
    }

    private static func databaseRetentionOptions(
        arguments: [String],
        helpText: String
    ) throws -> (
        projectRoot: URL?,
        requestPath: URL?,
        pretty: Bool,
        help: String?
    ) {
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
                return (projectRoot, requestPath, pretty, helpText)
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
        return (projectRoot, requestPath, pretty, nil)
    }

    private static func withRetentionSession<Result: Sendable>(
        projectRoot: URL,
        targetMountID: XcircuiteDatabaseMountID,
        databaseHost: any XcircuiteFlowCLIDatabaseHosting,
        operation: (any DesignDatabaseHandle) async throws -> Result
    ) async throws -> Result {
        let workspaceStore = try XcircuiteWorkspaceStore(
            projectRoot: projectRoot
        )
        let manifest = try await workspaceStore.loadManifest()
        let session = try await databaseHost.openWorkspace(
            projectRoot: projectRoot,
            manifest: manifest
        )
        do {
            let handle = try await session.handle(for: targetMountID)
            let result = try await operation(handle)
            try await requireCleanRetentionSessionShutdown(session)
            return result
        } catch {
            let termination = await session.shutdown()
            if case .cleanupFailed(let providerProfileIDs) = termination {
                throw XcircuiteFlowCLIError
                    .databaseRetentionAndCleanupFailed(
                        operation: String(describing: error),
                        providerProfileIDs: providerProfileIDs
                            .map(\.diagnosticDescription)
                            .sorted()
                    )
            }
            throw error
        }
    }

    private static func requireCleanRetentionSessionShutdown(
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
