import CircuiteFoundation
import DesignDatabaseCore
import Foundation
import Xcircuite

extension XcircuiteFlowCLICommand {
    static func publishDatabaseDisjointMerge(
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
                return publishDatabaseDisjointMergeHelpText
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
            throw XcircuiteFlowCLIError.databaseMergePublicationUnavailable
        }

        do {
            let request = try decodeJSONFile(
                XcircuiteFlowCLIDatabaseMergePublicationRequest.self,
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
                guard handle.authorizationGrants.contains(.proposeCandidate),
                      handle.authorizationGrants.contains(
                        .inspectOwnOperationOutcome
                      ) else {
                    throw XcircuiteFlowCLIError.databaseMergePublicationFailed(
                        "The mounted handle does not grant candidate publication and exact outcome inspection."
                    )
                }
                guard request.submission.candidate.baseRevision.databaseID
                        == handle.databaseID,
                      request.submission.candidate.parentRevisions
                        .allSatisfy({ $0.databaseID == handle.databaseID }),
                      request.submission.validatedStateRevision.databaseID
                        == handle.databaseID,
                      request.submission.validatedStateCommit.plan.databaseID
                        == handle.databaseID,
                      request.submission.candidate.parentRevisions.contains(
                        request.submission.validatedStateCommit.plan.baseRevision
                      ) else {
                    throw XcircuiteFlowCLIError.databaseMergePublicationFailed(
                        "Every exact merge-publication revision must belong to the mounted database."
                    )
                }
                guard let publisher = handle as? any DesignDisjointMergePublishing else {
                    throw XcircuiteFlowCLIError.databaseMergePublicationFailed(
                        "The mounted database handle does not expose validated merge publication."
                    )
                }
                let initialResult = try await publisher.publishDisjointMerge(
                    request.submission
                )
                let status: DesignDisjointMergePublicationStatus
                switch initialResult {
                case .published(let receipt):
                    status = .published(receipt)
                case .rejected(let rejection):
                    status = .rejected(rejection)
                case .outcomeUnknown(let unknown):
                    status = try await publisher
                        .disjointMergePublicationStatus(
                            operation: unknown.operation,
                            requestDigest: unknown.requestDigest
                        )
                }
                try validateMergePublicationStatus(
                    status,
                    submission: request.submission,
                    databaseID: handle.databaseID,
                    subjectScopeID: handle.authorizationSubjectScopeID
                )
                try await requireCleanMergePublicationSessionShutdown(session)
                return try encode(
                    XcircuiteFlowCLIDatabaseMergePublicationOutput(
                        targetMountID: request.targetMountID,
                        initialResult: initialResult,
                        status: status
                    ),
                    pretty: pretty
                )
            } catch {
                let termination = await session.shutdown()
                if case .cleanupFailed(let providerProfileIDs) = termination {
                    throw XcircuiteFlowCLIError
                        .databaseMergePublicationAndCleanupFailed(
                            publication: String(describing: error),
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
            throw XcircuiteFlowCLIError.databaseMergePublicationFailed(
                String(describing: error)
            )
        }
    }

    private static func validateMergePublicationStatus(
        _ status: DesignDisjointMergePublicationStatus,
        submission: DesignDisjointMergePublicationSubmission,
        databaseID: DesignDatabaseID,
        subjectScopeID: DesignAuthorizationSubjectScopeID
    ) throws {
        let operation = DesignDatabaseOperationReference(
            databaseID: databaseID,
            authorizationSubjectScopeID: subjectScopeID,
            operationID: submission.operationID
        )
        switch status {
        case .published(let receipt):
            guard receipt.operation == operation,
                  receipt.requestDigest == submission.requestDigest,
                  receipt.baseRevision == submission.candidate.baseRevision,
                  receipt.parentRevisions
                    == submission.candidate.parentRevisions,
                  receipt.validatedStateRevision
                    == submission.validatedStateRevision,
                  receipt.validatedStateCommitOperation.operationID
                    == submission.validatedStateCommit.operationID,
                  receipt.validatedStateCommitOperation.databaseID
                    == databaseID,
                  receipt.validatedStateCommitOperation
                    .authorizationSubjectScopeID == subjectScopeID,
                  receipt.validatedStateCommitRequestDigest
                    == submission.validatedStateCommit.requestDigest,
                  receipt.validatedStatePlanDigest
                    == submission.validatedStateCommit.plan.planDigest else {
                throw XcircuiteFlowCLIError.databaseMergePublicationFailed(
                    "The provider returned a publication receipt outside the exact request scope."
                )
            }
        case .rejected(let rejection):
            guard rejection.operation == operation,
                  rejection.requestDigest == submission.requestDigest else {
                throw XcircuiteFlowCLIError.databaseMergePublicationFailed(
                    "The provider returned a rejection outside the exact request scope."
                )
            }
        case .outcomeUnknown(let unknown):
            guard unknown.operation == operation,
                  unknown.requestDigest == submission.requestDigest else {
                throw XcircuiteFlowCLIError.databaseMergePublicationFailed(
                    "The provider returned an unknown outcome outside the exact request scope."
                )
            }
        case .notRecorded:
            throw XcircuiteFlowCLIError.databaseMergePublicationFailed(
                "The provider lost an accepted merge-publication operation."
            )
        }
    }

    private static func requireCleanMergePublicationSessionShutdown(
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
