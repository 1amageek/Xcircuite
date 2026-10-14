import DesignFlowKernel
import Foundation
import PDKCore
import PDKDiscovery
import PDKSourceCapture
import PDKKit
import PDKStandardViews

public struct PDKRuleDeckInspectionFlowStageExecutor: FlowStageExecutor {
    public let stageID: String
    public let toolID: String
    private let manifestInput: XcircuiteFlowInputReference
    private let assetID: String
    private let engine: any PDKRuleDeckInspecting
    private let support: PDKStageExecutionSupport

    public init(
        stageID: String = PDKOperation.ruleDeckInspection.rawValue,
        toolID: String = "pdk-rule-deck-inspection",
        manifestInput: XcircuiteFlowInputReference,
        assetID: String,
        engine: any PDKRuleDeckInspecting
    ) {
        self.stageID = stageID
        self.toolID = toolID
        self.manifestInput = manifestInput
        self.assetID = assetID
        self.engine = engine
        self.support = PDKStageExecutionSupport()
    }

    public static func local(
        stageID: String = PDKOperation.ruleDeckInspection.rawValue,
        manifestInput: XcircuiteFlowInputReference,
        assetID: String
    ) -> PDKRuleDeckInspectionFlowStageExecutor {
        PDKRuleDeckInspectionFlowStageExecutor(
            stageID: stageID,
            manifestInput: manifestInput,
            assetID: assetID,
            engine: LocalPDKRuleDeckInspector()
        )
    }

    public static func external(
        configuration: PDKExternalInspectionProcessConfiguration,
        stageID: String = PDKOperation.ruleDeckInspection.rawValue,
        toolID: String = "pdk-rule-deck-inspection",
        manifestInput: XcircuiteFlowInputReference,
        assetID: String,
        runner: any PDKExternalInspectionProcessRunning = TimedPDKExternalInspectionProcessRunner(),
        cleanupOwner: (any XcircuitePendingProcessCleanupRetaining)? = nil
    ) -> PDKRuleDeckInspectionFlowStageExecutor {
        PDKRuleDeckInspectionFlowStageExecutor(
            stageID: stageID,
            toolID: toolID,
            manifestInput: manifestInput,
            assetID: assetID,
            engine: ExternalPDKRuleDeckInspector(
                provider: ExternalPDKRuleDeckProcessProvider(
                    configuration: configuration,
                    stageID: stageID,
                    runner: runner,
                    cleanupOwner: cleanupOwner
                )
            )
        )
    }

    public func execute(
        stage: FlowStageDefinition,
        context: FlowExecutionContext
    ) async throws -> FlowStageResult {
        do {
            try await context.checkCancellation()
            try support.validate(stage: stage, stageID: stageID, toolID: toolID)
            let projectRoot = try context.xcircuiteProjectRoot()
            let manifestBinding = try await manifestInput.resolveArtifactReference(
                projectRoot: projectRoot,
                runDirectory: try context.xcircuiteRunDirectory(),
                infrastructure: context.infrastructure,
                artifactID: "pdk-manifest",
                kind: .technology,
                format: .json
            )
            let pdk = try await LocalPDKManifestLoader().loadExact(
                reference: manifestBinding.reference,
                at: manifestBinding.localLocator(),
                relativeTo: projectRoot,
                captureBudget: PDKSourceCapturePolicy.defaultBudget
            ).reference
            let request = PDKRuleDeckInspectionRequest(
                runID: context.runID,
                inputs: [pdk.manifestLocator],
                pdk: pdk,
                assetID: assetID,
                projectRootPath: try context.xcircuiteProjectRoot().path(percentEncoded: false)
            )
            let result = try await engine.execute(request)
            try await context.checkCancellation()
            let artifact = try await support.persistResult(result, stageID: stageID, context: context)
            return support.stageResult(result: result, stageID: stageID, artifact: artifact)
        } catch let cancellationError as FlowRunCancellationError {
            throw cancellationError
        } catch {
            return support.failureResult(
                stageID: stageID,
                code: "PDK_RULE_DECK_EXECUTION_ERROR",
                message: error.localizedDescription
            )
        }
    }
}
