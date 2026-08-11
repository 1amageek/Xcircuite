import DesignDatabaseCore
import Foundation
import Xcircuite

extension XcircuiteFlowCLICommand {
    static func assessDatabaseDisjointMerge(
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
                return assessDatabaseDisjointMergeHelpText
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
            throw XcircuiteFlowCLIError.databaseMergeAssessmentUnavailable
        }

        do {
            let request = try decodeJSONFile(
                XcircuiteFlowCLIDatabaseMergeAssessmentRequest.self,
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
                    throw XcircuiteFlowCLIError.databaseMergeAssessmentFailed(
                        "The mounted handle does not grant read access."
                    )
                }
                let revisions = [
                    request.merge.baseRevision,
                    request.merge.leftRevision,
                    request.merge.rightRevision,
                ]
                guard revisions.allSatisfy({
                    $0.databaseID == handle.databaseID
                }) else {
                    throw XcircuiteFlowCLIError.databaseMergeAssessmentFailed(
                        "Every exact merge revision must belong to the mounted database."
                    )
                }
                let assessment = try await handle.assessDisjointMerge(
                    request.merge
                )
                try validate(
                    assessment,
                    matches: request.merge
                )
                try await requireCleanMergeAssessmentSessionShutdown(session)
                return try encode(
                    XcircuiteFlowCLIDatabaseMergeAssessmentOutput(
                        targetMountID: request.targetMountID,
                        assessment: assessment
                    ),
                    pretty: pretty
                )
            } catch {
                let termination = await session.shutdown()
                if case .cleanupFailed(let providerProfileIDs) = termination {
                    throw XcircuiteFlowCLIError
                        .databaseMergeAssessmentAndCleanupFailed(
                            assessment: String(describing: error),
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
            throw XcircuiteFlowCLIError.databaseMergeAssessmentFailed(
                String(describing: error)
            )
        }
    }

    private static func validate(
        _ assessment: DesignDisjointMergeAssessment,
        matches request: DesignDisjointMergeRequest
    ) throws {
        let requestRevisions = Set([
            request.baseRevision,
            request.leftRevision,
            request.rightRevision,
        ])
        let resourceReport: DesignDisjointMergeResourceReport
        switch assessment {
        case .requiresSemanticValidation(let candidate):
            guard candidate.baseRevision == request.baseRevision,
                  Set(candidate.parentRevisions) == Set([
                      request.leftRevision,
                      request.rightRevision,
                  ]) else {
                throw XcircuiteFlowCLIError.databaseMergeAssessmentFailed(
                    "The provider returned a merge candidate for another revision set."
                )
            }
            resourceReport = candidate.resourceReport
        case .conflict(let conflict):
            guard conflict.revisions.contains(request.baseRevision),
                  conflict.revisions.allSatisfy(requestRevisions.contains) else {
                throw XcircuiteFlowCLIError.databaseMergeAssessmentFailed(
                    "The provider returned a merge conflict for another revision set."
                )
            }
            resourceReport = conflict.resourceReport
        }
        guard resourceReport.maximumFacetComparisonCount
                == request.budget.maximumFacetComparisonCount,
              resourceReport.maximumAncestryRevisionCount
                == request.budget.maximumAncestryRevisionCount else {
            throw XcircuiteFlowCLIError.databaseMergeAssessmentFailed(
                "The provider returned a merge assessment for another resource budget."
            )
        }
    }

    private static func requireCleanMergeAssessmentSessionShutdown(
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
