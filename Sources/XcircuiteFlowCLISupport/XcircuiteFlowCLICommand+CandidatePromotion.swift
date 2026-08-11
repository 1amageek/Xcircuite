import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import Xcircuite

extension XcircuiteFlowCLICommand {
    static func promoteCandidateReference(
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
                return promoteCandidateReferenceHelpText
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
                XcircuiteFlowCLICandidatePromotionRequest.self,
                from: requestPath,
                option: "--request"
            )
            let workspaceStore = try XcircuiteWorkspaceStore(
                projectRoot: projectRoot
            )
            let decision = try await workspaceStore.readJSON(
                FlowCandidatePromotionDecision.self,
                from: command.policyArtifacts.decision
            )
            let authorization = try await workspaceStore.readJSON(
                FlowCandidatePromotionAuthorization.self,
                from: command.policyArtifacts.authorization
            )
            let runManifest = try await workspaceStore.loadRunManifest(
                runID: decision.runID
            )
            let requiredArtifacts = [
                command.policyArtifacts.decision,
                command.policyArtifacts.authorization,
                command.promotionRequest.evidenceBindingArtifact,
                command.promotionRequest.designDiffArtifact,
            ] + command.promotionRequest.approvalArtifacts
            for artifact in requiredArtifacts {
                guard runManifest.artifacts.contains(artifact) else {
                    throw XcircuiteFlowCLIError.candidatePromotionFailed(
                        "Required artifact '\(artifact.logicalID)' is not retained by run '\(decision.runID)'."
                    )
                }
                _ = try await workspaceStore.verify(artifact)
            }
            let retainedEvidence = try await workspaceStore.readJSON(
                FlowCandidateEvidenceBinding.self,
                from: command.promotionRequest.evidenceBindingArtifact
            )
            guard retainedEvidence == command.promotionRequest.evidenceBinding else {
                throw XcircuiteFlowCLIError.candidatePromotionFailed(
                    "The retained candidate evidence does not match the promotion request."
                )
            }
            let retainedDesignDiff = try await workspaceStore.readJSON(
                DesignRevisionDiff.self,
                from: command.promotionRequest.designDiffArtifact
            )
            guard retainedDesignDiff.fromRevision
                    == retainedEvidence.baseRevision,
                  retainedDesignDiff.toRevision
                    == retainedEvidence.candidateRevision else {
                throw XcircuiteFlowCLIError.candidatePromotionFailed(
                    "The retained design diff does not match the exact candidate revision pair."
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
                ).promote(
                    authorization: authorization,
                    decision: decision,
                    request: command.promotionRequest,
                    operationID: command.operationID
                )
                try await requireCleanPromotionSessionShutdown(session)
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

    private static func requireCleanPromotionSessionShutdown(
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
