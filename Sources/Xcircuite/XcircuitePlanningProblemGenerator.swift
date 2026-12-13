import DRCEngine
import Foundation
import LVSEngine
import PEXEngine
import DesignFlowKernel
import CircuiteFoundation
import CircuiteFoundationFileSystem

public struct XcircuitePlanningProblemGenerator: Sendable {
    private let workspaceStore: XcircuiteWorkspaceStore
    private let artifactStore: XcircuitePlanningArtifactStore
    private let translatorRegistry: XcircuitePlanningTranslatorRegistry?
    private let operationRegistry: XcircuiteOperationRegistry

    public init(
        workspaceStore: XcircuiteWorkspaceStore,
        artifactStore: XcircuitePlanningArtifactStore,
        translatorRegistry: XcircuitePlanningTranslatorRegistry? = nil,
        operationRegistry: XcircuiteOperationRegistry = .empty
    ) {
        self.workspaceStore = workspaceStore
        self.artifactStore = artifactStore
        self.translatorRegistry = translatorRegistry
        self.operationRegistry = operationRegistry
    }

    public func generateRepairProblem(
        request: XcircuitePlanningProblemGenerationRequest,
        projectRoot: URL
    ) async throws -> XcircuitePlanningProblemGenerationResult {
        try FlowIdentifierValidator().validate(request.runID, kind: .runID)
        let manifest = try await loadRunManifest(runID: request.runID)
        let summaryBinding = try await requiredBinding(
            explicitPath: request.summaryPath,
            artifactID: request.summaryArtifactID ?? request.source.rawValue,
            manifest: manifest,
            runID: request.runID,
            projectRoot: projectRoot
        )
        let layoutBinding = try await optionalBinding(
            explicitPath: request.layoutPath,
            artifactID: request.layoutArtifactID,
            manifest: manifest,
            runID: request.runID,
            projectRoot: projectRoot
        )
        let actionDomainBinding = try await optionalBinding(
            explicitPath: request.actionDomainPath,
            artifactID: request.actionDomainArtifactID ?? XcircuitePlanningArtifactStore.actionDomainArtifactID,
            manifest: manifest,
            runID: request.runID,
            projectRoot: projectRoot,
            missingDefaultIsAllowed: true
        )
        let technologyBinding = try await optionalBinding(
            explicitPath: request.technologyPath,
            artifactID: request.technologyArtifactID,
            manifest: manifest,
            runID: request.runID,
            projectRoot: projectRoot
        )
        let repairHintBinding = try await optionalBinding(
            explicitPath: request.repairHintPath,
            artifactID: request.repairHintArtifactID,
            manifest: manifest,
            runID: request.runID,
            projectRoot: projectRoot
        )
        let metricReportBinding = try await optionalBinding(
            explicitPath: request.metricReportPath,
            artifactID: nil,
            manifest: manifest,
            runID: request.runID,
            projectRoot: projectRoot,
            explicitLogicalID: "planning-metric-report-input"
        )
        let summaryPath = summaryBinding.path
        let layoutPath = layoutBinding?.path
        let actionDomainPath = actionDomainBinding?.path
        let technologyPath = technologyBinding?.path
        let repairHintPath = repairHintBinding?.path
        let resolvedTranslatorRegistry: XcircuitePlanningTranslatorRegistry
        if let translatorRegistry {
            resolvedTranslatorRegistry = translatorRegistry
        } else {
            resolvedTranslatorRegistry = try XcircuitePlanningTranslatorRegistry(
                translators: XcircuiteDefaultPlanningTranslators.make()
            )
        }
        let translator: any XcircuitePlanningProblemTranslating
        do {
            translator = try resolvedTranslatorRegistry.translator(for: request.source)
        } catch XcircuitePlanningTranslatorRegistryError.unsupportedSource(_) {
            throw XcircuitePlanningProblemGenerationError.unsupportedSource(
                request.source.rawValue
            )
        }
        let context = XcircuitePlanningTranslationContext(
            request: request,
            summaryPath: summaryPath,
            summaryData: try await workspaceStore.verifiedData(for: summaryBinding),
            layoutPath: layoutPath,
            technologyPath: technologyPath,
            repairHintPath: repairHintPath,
            repairHintData: try await optionalData(for: repairHintBinding),
            metricReportData: try await optionalData(for: metricReportBinding),
            actionDomainPath: actionDomainPath,
            summaryArtifact: summaryBinding
        )
        let draft = try await translator.translate(context)
        let problem = try await XcircuiteCandidateActionProposer(
            operationRegistry: operationRegistry
        ).attachExecutableActions(to: draft)
        guard !problem.candidateActions.isEmpty else {
            throw XcircuitePlanningProblemGenerationError
                .noExecutableCandidateActions(source: request.source.rawValue)
        }

        let resolvedActionDomainBinding: FlowArtifactBinding
        if let actionDomainBinding {
            resolvedActionDomainBinding = actionDomainBinding
        } else {
            let snapshot = try XcircuiteActionDomainSnapshotBuilder(
                operationRegistry: operationRegistry
            ).snapshot(
                runID: request.runID,
                generatedAt: ISO8601DateFormatter().string(from: Date())
            )
            resolvedActionDomainBinding = try await artifactStore
                .persistActionDomainSnapshot(
                    snapshot,
                    runID: request.runID,
                    projectRoot: projectRoot
                )
        }
        let actionDomainSnapshot = try await workspaceStore.readJSON(
            XcircuitePlanningActionDomainSnapshot.self,
            from: resolvedActionDomainBinding
        )
        try requireRegistryProjectedActions(
            problem.candidateActions,
            actionDomainSnapshot: actionDomainSnapshot
        )

        let problemArtifact = try await artifactStore.persistPlanningProblem(
            problem,
            runID: request.runID,
            projectRoot: projectRoot
        )
        return XcircuitePlanningProblemGenerationResult(
            status: "generated",
            runID: request.runID,
            source: request.source,
            problemID: problem.problemID,
            summaryPath: summaryPath,
            layoutPath: layoutPath,
            layoutNetlistPath: request.layoutNetlistPath,
            schematicNetlistPath: request.schematicNetlistPath,
            sourceNetlistPath: request.sourceNetlistPath,
            technologyPath: technologyPath,
            metricReportPath: request.metricReportPath,
            repairHintPath: repairHintPath,
            actionDomainPath: resolvedActionDomainBinding.path,
            problemArtifact: problemArtifact
        )
    }

    private func requireRegistryProjectedActions(
        _ actions: [XcircuitePlanningCandidateAction],
        actionDomainSnapshot: XcircuitePlanningActionDomainSnapshot
    ) throws {
        for action in actions {
            let key = XcircuiteOperationKey(
                domainID: action.domainID,
                operationID: action.operationID
            )
            let registration = operationRegistry.registration(for: key)
            let projectedOperation = actionDomainSnapshot.domains
                .first { $0.domainID == action.domainID }?
                .operations
                .first { $0.operationID == action.operationID }
            guard operationRegistry.isCandidateMutationExecutable(key),
                  let registration,
                  projectedOperation?.candidateMutationExecutable == true,
                  projectedOperation?.registrationKind == registration.kind,
                  projectedOperation?.handlerVersion == registration.handlerVersion,
                  projectedOperation?.handlerIdentity == registration.handlerIdentity else {
                throw XcircuitePlanningProblemGenerationError
                    .actionDomainRegistrationMismatch(
                        actionID: action.actionID,
                        domainID: action.domainID,
                        operationID: action.operationID
                    )
            }
        }
    }

    private func loadRunManifest(runID: String) async throws -> FlowRunManifest {
        return try await workspaceStore.loadRunManifest(runID: runID)
    }

    private func optionalData(for binding: FlowArtifactBinding?) async throws -> Data? {
        guard let binding else { return nil }
        return try await workspaceStore.verifiedData(for: binding)
    }

    private func requiredBinding(
        explicitPath: String?,
        artifactID: String?,
        manifest: FlowRunManifest,
        runID: String,
        projectRoot: URL
    ) async throws -> FlowArtifactBinding {
        if let explicitPath {
            return try await explicitBinding(
                path: explicitPath,
                logicalID: artifactID ?? "planning-summary-input"
            )
        }
        guard let artifactID else {
            throw XcircuitePlanningProblemGenerationError.missingSummaryReference
        }
        return try await uniqueVerifiedBinding(
            artifactID: artifactID,
            manifest: manifest,
            runID: runID,
            projectRoot: projectRoot
        )
    }

    private func optionalBinding(
        explicitPath: String?,
        artifactID: String?,
        manifest: FlowRunManifest,
        runID: String,
        projectRoot: URL,
        missingDefaultIsAllowed: Bool = false,
        explicitLogicalID: String = "planning-explicit-input"
    ) async throws -> FlowArtifactBinding? {
        if let explicitPath {
            return try await explicitBinding(
                path: explicitPath,
                logicalID: artifactID ?? explicitLogicalID
            )
        }
        guard let artifactID else {
            return nil
        }
        let matches = manifest.artifacts.filter { $0.artifactID == artifactID }
        guard !matches.isEmpty else {
            if missingDefaultIsAllowed {
                return nil
            }
            throw XcircuitePlanningProblemGenerationError.artifactNotFound(runID: runID, artifactID: artifactID)
        }
        guard matches.count == 1 else {
            throw XcircuitePlanningProblemGenerationError.duplicateArtifactReference(
                runID: runID,
                artifactID: artifactID,
                count: matches.count
            )
        }
        let binding = matches[0]
        try await validateArtifactIntegrity(binding)
        return binding
    }

    private func explicitBinding(
        path: String,
        logicalID: String
    ) async throws -> FlowArtifactBinding {
        do {
            let binding = try await workspaceStore.makeArtifactBinding(
                forProjectRelativePath: path,
                logicalID: logicalID,
                role: .input,
                kind: .other,
                format: .json
            )
            try await validateArtifactIntegrity(binding)
            return binding
        } catch ArtifactReferenceError.fileNotFound, XcircuiteWorkspaceStoreError.missingArtifact {
            throw XcircuitePlanningProblemGenerationError.explicitPathNotFound(path: path)
        }
    }

    private func uniqueVerifiedBinding(
        artifactID: String,
        manifest: FlowRunManifest,
        runID: String,
        projectRoot: URL
    ) async throws -> FlowArtifactBinding {
        let matches = manifest.artifacts.filter { $0.artifactID == artifactID }
        guard !matches.isEmpty else {
            throw XcircuitePlanningProblemGenerationError.artifactNotFound(runID: runID, artifactID: artifactID)
        }
        guard matches.count == 1 else {
            throw XcircuitePlanningProblemGenerationError.duplicateArtifactReference(
                runID: runID,
                artifactID: artifactID,
                count: matches.count
            )
        }
        let binding = matches[0]
        try await validateArtifactIntegrity(binding)
        return binding
    }

    private func validateArtifactIntegrity(
        _ binding: FlowArtifactBinding
    ) async throws {
        let integrity = await workspaceStore.verifyArtifact(binding)
        guard integrity.isVerified else {
            throw XcircuitePlanningProblemGenerationError.artifactIntegrityFailed(
                artifactID: binding.logicalID,
                path: binding.path,
                status: integrity.flowVerificationStatus,
                message: integrity.diagnosticMessage
            )
        }
    }
}
