import CircuiteFoundation
import DesignFlowKernel
import Foundation
import ReleaseCore
import ReleaseEngine
import ToolQualification

public struct ReleaseAuthorizationFlowStageExecutor: FlowStageExecutor {
    public typealias AuthorizerFactory = @Sendable (URL) throws -> any ReleaseAuthorizing

    public let stageID: String
    public let toolID: String
    private let requestInput: XcircuiteFlowInputReference
    private let authorizerFactory: AuthorizerFactory?
    private let workspaceSession: XcircuiteWorkspaceSession?
    private let rootCommitInput: XcircuiteFlowInputReference?
    private let maximumObservationAgeSeconds: Double?
    private let support: ReleaseStageExecutionSupport

    public init(
        stageID: String = "release.authorization",
        toolID: String = "native-release-authorization",
        requestInput: XcircuiteFlowInputReference,
        authorizerFactory: AuthorizerFactory? = nil,
        workspaceSession: XcircuiteWorkspaceSession? = nil,
        rootCommitInput: XcircuiteFlowInputReference? = nil,
        maximumObservationAgeSeconds: Double? = nil
    ) {
        self.stageID = stageID
        self.toolID = toolID
        self.requestInput = requestInput
        self.authorizerFactory = authorizerFactory
        self.workspaceSession = workspaceSession
        self.rootCommitInput = rootCommitInput
        self.maximumObservationAgeSeconds = maximumObservationAgeSeconds
        self.support = ReleaseStageExecutionSupport()
    }

    public func execute(
        stage: FlowStageDefinition,
        context: FlowExecutionContext
    ) async throws -> FlowStageResult {
        do {
            try await context.checkCancellation()
            try support.validate(stage: stage, stageID: stageID, toolID: toolID)
            let requestURL = try await requestInput.resolveExisting(
                projectRoot: try context.xcircuiteProjectRoot(),
                runDirectory: try context.xcircuiteRunDirectory(),
                infrastructure: context.infrastructure
            )
            let requestData = try Data(contentsOf: requestURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let decodedRequest = try decoder.decode(
                ReleaseAuthorizationRequest.self,
                from: requestData
            )
            let projectRoot = try context.xcircuiteProjectRoot()
            if let requestedProjectRoot = decodedRequest.projectRoot,
               URL(fileURLWithPath: requestedProjectRoot).standardizedFileURL
                != projectRoot.standardizedFileURL {
                return support.failureResult(
                    stageID: stage.stageID,
                    code: "RELEASE_AUTHORIZATION_PROJECT_ROOT_MISMATCH",
                    message: "Release authorization request project root does not match the flow context."
                )
            }
            let request = ReleaseAuthorizationRequest(
                rootRevision: decodedRequest.rootRevision,
                runID: decodedRequest.runID,
                stageID: decodedRequest.stageID,
                signoffBundle: decodedRequest.signoffBundle,
                exactReleaseBundle: decodedRequest.exactReleaseBundle,
                approval: decodedRequest.approval,
                approvalArtifacts: decodedRequest.approvalArtifacts,
                qualificationRecordArtifacts: decodedRequest.qualificationRecordArtifacts,
                artifactBindings: decodedRequest.artifactBindings,
                additionalContentIdentities: decodedRequest.additionalContentIdentities,
                toolTrustDecisions: decodedRequest.toolTrustDecisions,
                toolQualificationRequests: decodedRequest.toolQualificationRequests,
                requiredToolIDs: decodedRequest.requiredToolIDs,
                evaluatedAt: decodedRequest.evaluatedAt,
                projectRoot: projectRoot.path
            )
            let requestArtifact = try await support.persistRequest(
                try support.encodeRequest(request),
                stageID: stageID,
                artifactID: "release-authorization-request",
                context: context
            )
            guard request.runID == context.runID else {
                return support.failureResult(
                    stageID: stage.stageID,
                    code: "RELEASE_AUTHORIZATION_RUN_ID_MISMATCH",
                    message: "Release authorization request run ID does not match the flow context."
                )
            }
            guard request.stageID == stage.stageID else {
                return support.failureResult(
                    stageID: stage.stageID,
                    code: "RELEASE_AUTHORIZATION_STAGE_ID_MISMATCH",
                    message: "Release authorization request stage ID does not match the flow stage."
                )
            }

            let engineResult: ReleaseAuthorizationResult
            if let authorizerFactory {
                engineResult = try await authorizerFactory(projectRoot).execute(request)
            } else {
                guard let workspaceSession, let maximumObservationAgeSeconds else {
                    throw XcircuiteRuntimeError.invalidConfiguration(
                        "Release authorization requires an authenticated workspace session and explicit observation-age policy.")
                }
                let store = try context.infrastructure as? XcircuiteWorkspaceStore
                    ?? XcircuiteWorkspaceStore(projectRoot: projectRoot)
                let ledger = try await store.loadAttestedRunLedger(runID: request.runID)
                let rootCommit: FlowArtifactBinding
                if let rootCommitInput {
                    rootCommit = try await rootCommitInput.resolveArtifactReference(projectRoot: projectRoot,
                        runDirectory: context.xcircuiteRunDirectory(), infrastructure: context.infrastructure,
                        artifactID: "candidate-commit-execution", kind: .report, format: .json)
                } else {
                    let candidates = ledger.artifacts.filter { $0.logicalID == "candidate-commit-execution" }
                    let approved = candidates.filter { $0.reference == request.approval.evidence.plan.reference }
                    let selected = approved.count == 1 ? approved : candidates
                    guard selected.count == 1, let bound = selected.first else {
                        throw XcircuiteRuntimeError.invalidConfiguration("Release requires one exact run-owned root commit.")
                    }
                    rootCommit = bound
                }
                let reader = try await XcircuiteReleaseExactFactsReader.open(runID: request.runID,
                    rootCommit: rootCommit, workspaceStore: store, workspaceSession: workspaceSession,
                    budget: XcircuiteDependencyResolutionBudget())
                do {
                    engineResult = try await Self.makeDefaultAuthorizer(projectRoot: projectRoot,
                        exactFactsReader: reader,
                        observationPolicy: ReleaseExactObservationPolicy(
                            maximumObservationAgeSeconds: maximumObservationAgeSeconds)).execute(request)
                } catch {
                    let cleanup = await reader.close()
                    if case .cleanupFailed(let failures) = cleanup {
                        throw XcircuiteRuntimeError.invalidConfiguration(
                            "Release failed: \(error); cleanup failed: \(failures.map(\.diagnosticDescription).joined(separator: ", "))")
                    }
                    throw error
                }
                if case .cleanupFailed(let failures) = await reader.close() {
                    throw XcircuiteRuntimeError.invalidConfiguration(
                        "Release cleanup failed before result persistence: \(failures.map(\.diagnosticDescription).joined(separator: ", "))")
                }
            }
            if let contractFailure = Self.authorizationContractFailure(
                engineResult,
                request: request
            ) {
                return support.failureResult(
                    stageID: stage.stageID,
                    code: "RELEASE_AUTHORIZATION_RESULT_INVALID",
                    message: contractFailure
                )
            }
            let result = try ReleaseAuthorizationResult(
                status: engineResult.status,
                signoffBundle: engineResult.signoffBundle,
                exactReleaseBundle: engineResult.exactReleaseBundle,
                approval: engineResult.approval,
                diagnostics: engineResult.diagnostics,
                provenance: try support.provenance(
                    engineResult.evidence.provenance,
                    retaining: requestArtifact
                )
            )
            try await context.checkCancellation()
            let resultArtifact = try await support.persistResult(
                result,
                stageID: stageID,
                artifactID: "release-authorization-result",
                context: context,
                producer: result.evidence.provenance.producer
            )
            let diagnostics = result.diagnostics.map(Self.flowDiagnostic)
            let authorized = result.status == .authorized
            let gateStatus: FlowGateStatus = authorized ? .passed : .blocked
            let authorizationArtifacts = try result.artifactBindings.map {
                try $0.flowBinding(producer: result.evidence.provenance.producer)
            }
            return FlowStageResult(
                stageID: stage.stageID,
                status: authorized ? .succeeded : .blocked,
                diagnostics: diagnostics,
                gates: [FlowGateResult(
                    gateID: "release-authorization",
                    status: gateStatus,
                    diagnostics: diagnostics
                )],
                artifacts: [requestArtifact, resultArtifact] + authorizationArtifacts
            )
        } catch let cancellationError as FlowRunCancellationError {
            throw cancellationError
        } catch {
            if authorizerFactory == nil, let workspaceSession,
               case .cleanupFailed(let failures) = await workspaceSession.shutdown() {
                return support.failureResult(stageID: stage.stageID,
                    code: "RELEASE_AUTHORIZATION_CLEANUP_FAILED",
                    message: "Release failed: \(error); cleanup failed: \(failures.map(\.diagnosticDescription).joined(separator: ", "))")
            }
            return support.failureResult(
                stageID: stage.stageID,
                code: "RELEASE_AUTHORIZATION_EXECUTION_ERROR",
                message: error.localizedDescription
            )
        }
    }

    public static func makeDefaultAuthorizer(projectRoot: URL,
        exactFactsReader: any ReleaseExactFactsReading,
        observationPolicy: ReleaseExactObservationPolicy) throws -> any ReleaseAuthorizing {
        let store = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        let qualificationEngine = DefaultToolQualificationEngine(
            artifactReader: store,
            producer: try ProducerIdentity(
                kind: .engine,
                identifier: "xcircuite.release-authorization",
                version: "1.0.0"
            )
        )
        return DefaultReleaseAuthorizer(
            qualificationEngine: qualificationEngine,
            exactFactsReader: exactFactsReader,
            observationPolicy: observationPolicy,
            artifactReader: store,
            approvalAuthenticator: AttestedReleaseApprovalAuthenticator(
                ledgerReader: store,
                artifactReader: store
            )
        )
    }

    private static func flowDiagnostic(_ diagnostic: DesignDiagnostic) -> FlowDiagnostic {
        let severity: FlowDiagnosticSeverity
        switch diagnostic.severity {
        case .information:
            severity = .info
        case .warning:
            severity = .warning
        case .error:
            severity = .error
        }
        return FlowDiagnostic(
            severity: severity,
            code: diagnostic.code.rawValue,
            message: diagnostic.detail ?? diagnostic.summary
        )
    }

    private static func authorizationContractFailure(
        _ result: ReleaseAuthorizationResult,
        request: ReleaseAuthorizationRequest
    ) -> String? {
        guard result.schemaVersion == ReleaseAuthorizationResult.currentSchemaVersion,
              result.approval == request.approval,
              result.evidence.artifacts == result.artifacts else {
            return "Release authorization returned an inconsistent approval or evidence projection."
        }
        switch result.status {
        case .authorized:
            guard result.signoffBundle == request.signoffBundle,
                  result.exactReleaseBundle == request.exactReleaseBundle,
                  result.artifactBindings == [request.signoffBundle.artifact],
                  result.diagnostics.allSatisfy({ $0.severity != .error }),
                  result.evidence.provenance.inputs.contains(
                    request.signoffBundle.artifact.reference
                  ),
                  result.evidence.provenance.inputs.contains(
                    request.approval.evidence.plan.reference
                  ) else {
                return "Authorized release output is not bound to the exact bundle, approval plan, and provenance inputs."
            }
        case .blocked:
            guard result.signoffBundle == nil,
                  result.exactReleaseBundle == nil,
                  result.artifactBindings.isEmpty else {
                return "Blocked release output must not expose an authorized signoff bundle."
            }
        }
        return nil
    }
}
