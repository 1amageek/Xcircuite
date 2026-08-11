import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import Xcircuite

extension XcircuiteFlowCLICommand {
    static func reconcileCandidateReferencePromotion(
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
                return reconcileCandidateReferencePromotionHelpText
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
            throw XcircuiteFlowCLIError.candidatePromotionUnavailable
        }

        do {
            let command = try decodeJSONFile(
                XcircuiteFlowCLICandidatePromotionReconciliationRequest.self,
                from: requestPath,
                option: "--request"
            )
            let workspaceStore = try XcircuiteWorkspaceStore(
                projectRoot: projectRoot
            )
            let priorRecord = try await workspaceStore.readJSON(
                XcircuiteCandidatePromotionRecord.self,
                from: command.priorPromotionArtifact
            )
            let runManifest = try await workspaceStore.loadRunManifest(
                runID: priorRecord.runID
            )
            for artifact in [
                command.priorPromotionArtifact,
                command.authorizationArtifact,
            ] {
                guard runManifest.artifacts.contains(artifact) else {
                    throw XcircuiteFlowCLIError.candidatePromotionFailed(
                        "Required reconciliation artifact '\(artifact.logicalID)' is not retained by run '\(priorRecord.runID)'."
                    )
                }
                _ = try await workspaceStore.verify(artifact)
            }
            let authorization = try await workspaceStore.readJSON(
                FlowCandidatePromotionAuthorization.self,
                from: command.authorizationArtifact
            )
            guard authorization == priorRecord.authorization else {
                throw XcircuiteFlowCLIError.candidatePromotionFailed(
                    "The retained authorization does not match the prior promotion record."
                )
            }
            guard case .outcomeUnknown(let initialUnknown)
                    = priorRecord.initialResult,
                  case .outcomeUnknown(let latestUnknown)
                    = priorRecord.status,
                  initialUnknown.operation == priorRecord.operation,
                  initialUnknown.requestDigest == priorRecord.requestDigest,
                  latestUnknown.operation == priorRecord.operation,
                  latestUnknown.requestDigest == priorRecord.requestDigest else {
                throw XcircuiteFlowCLIError.candidatePromotionFailed(
                    "Only an exact retained promotion record whose latest status is outcomeUnknown can be reconciled."
                )
            }

            let manifest = try await workspaceStore.loadManifest()
            let session = try await databaseHost.openWorkspace(
                projectRoot: projectRoot,
                manifest: manifest
            )
            do {
                let handle = try await session.handle(
                    for: command.targetMountID
                )
                let execution = try await XcircuiteCandidatePromotionExecutor(
                    handle: handle,
                    ledger: workspaceStore
                ).reconcile(
                    authorization: authorization,
                    runID: priorRecord.runID,
                    operation: priorRecord.operation,
                    requestDigest: priorRecord.requestDigest
                )
                try await requireCleanPromotionReconciliationShutdown(session)
                return try encode(
                    XcircuiteFlowCLICandidatePromotionOutput(
                        targetMountID: command.targetMountID,
                        execution: execution
                    ),
                    pretty: pretty
                )
            } catch {
                let termination = await session.shutdown()
                if case .cleanupFailed(let providerProfileIDs) = termination {
                    throw XcircuiteFlowCLIError
                        .candidatePromotionAndCleanupFailed(
                            promotion: String(describing: error),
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
            throw XcircuiteFlowCLIError.candidatePromotionFailed(
                String(describing: error)
            )
        }
    }

    private static func requireCleanPromotionReconciliationShutdown(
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
