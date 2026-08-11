import DesignDatabaseCore
import DesignDatabaseService
import Foundation
import Xcircuite

extension XcircuiteFlowCLICommand {
    static func serveDatabase(
        arguments: [String],
        context: XcircuiteFlowCLIExecutionContext
    ) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var requestPath: URL?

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
            case "--help", "-h":
                return serveDatabaseHelpText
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
            throw XcircuiteFlowCLIError.databaseServiceUnavailable
        }

        do {
            let request = try decodeJSONFile(
                XcircuiteFlowCLIDatabaseServiceRequest.self,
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
            var service: InProcessDesignDatabaseService?
            do {
                let handle = try await session.handle(
                    for: request.targetMountID
                )
                let remoteConfiguration = try request.remoteConfiguration()
                let createdService = InProcessDesignDatabaseService(
                    database: handle,
                    schemas: [],
                    configuration: try request.serviceConfiguration()
                )
                service = createdService
                let dispatcher = DesignDatabaseServiceRemoteDispatcher(
                    service: createdService,
                    subjectContext:
                        DesignDatabaseServiceAuthenticatedSubjectContext(
                            authorizationSubjectScopeID:
                                handle.authorizationSubjectScopeID,
                            serviceShutdownAuthorized:
                                handle.authorizationGrants.contains(.administer)
                        ),
                    configuration: remoteConfiguration
                )
                _ = try await DesignDatabaseServiceStandardIOHost.run(
                    dispatcher: dispatcher,
                    wireCodecBudget: remoteConfiguration.wireCodecBudget
                )
            } catch {
                let cleanup = await serviceCleanupFailures(
                    service: service,
                    session: session
                )
                guard cleanup.isEmpty else {
                    throw XcircuiteFlowCLIError
                        .databaseServiceAndCleanupFailed(
                            service: String(describing: error),
                            cleanup: cleanup
                        )
                }
                throw error
            }

            let cleanup = await serviceCleanupFailures(
                service: service,
                session: session
            )
            guard cleanup.isEmpty else {
                throw XcircuiteFlowCLIError.databaseServiceAndCleanupFailed(
                    service: "The standard-I/O host terminated.",
                    cleanup: cleanup
                )
            }
            return ""
        } catch let error as XcircuiteFlowCLIError {
            throw error
        } catch {
            throw XcircuiteFlowCLIError.databaseServiceFailed(
                String(describing: error)
            )
        }
    }

    private static func serviceCleanupFailures(
        service: InProcessDesignDatabaseService?,
        session: XcircuiteWorkspaceSession
    ) async -> [String] {
        var failures: [String] = []
        if let service {
            let termination = await service.shutdown()
            if case .cleanupFailed(let reason) = termination {
                failures.append("database service: \(reason)")
            }
        }
        if case .cleanupFailed(let providerFailures) = await session.shutdown() {
            failures.append(contentsOf: providerFailures.map {
                "workspace provider: \($0.diagnosticDescription)"
            })
        }
        return failures.sorted()
    }
}
