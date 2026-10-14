import DesignFlowKernel
import Foundation
import PDKCore
import PDKDiscovery
import PDKSourceCapture
import PDKKit
import PDKStandardViews

public struct PDKStandardViewInspectionFlowStageExecutor: FlowStageExecutor {
    public let stageID: String
    public let toolID: String
    private let manifestInput: XcircuiteFlowInputReference
    private let assetID: String
    private let format: PDKStandardViewFormat
    private let engine: any PDKManifestViewInspecting
    private let support: PDKStageExecutionSupport

    public init(
        stageID: String = PDKOperation.standardViewInspection.rawValue,
        toolID: String = "pdk-standard-view-inspection",
        manifestInput: XcircuiteFlowInputReference,
        assetID: String,
        format: PDKStandardViewFormat,
        engine: any PDKManifestViewInspecting
    ) {
        self.stageID = stageID
        self.toolID = toolID
        self.manifestInput = manifestInput
        self.assetID = assetID
        self.format = format
        self.engine = engine
        self.support = PDKStageExecutionSupport()
    }

    public static func local(
        stageID: String = PDKOperation.standardViewInspection.rawValue,
        manifestInput: XcircuiteFlowInputReference,
        assetID: String,
        format: PDKStandardViewFormat
    ) -> PDKStandardViewInspectionFlowStageExecutor {
        PDKStandardViewInspectionFlowStageExecutor(
            stageID: stageID,
            manifestInput: manifestInput,
            assetID: assetID,
            format: format,
            engine: LocalPDKManifestViewInspector()
        )
    }

    public static func external(
        configuration: PDKExternalInspectionProcessConfiguration,
        stageID: String = PDKOperation.standardViewInspection.rawValue,
        toolID: String = "pdk-standard-view-inspection",
        manifestInput: XcircuiteFlowInputReference,
        assetID: String,
        format: PDKStandardViewFormat,
        runner: any PDKExternalInspectionProcessRunning = TimedPDKExternalInspectionProcessRunner(),
        cleanupOwner: (any XcircuitePendingProcessCleanupRetaining)? = nil
    ) -> PDKStandardViewInspectionFlowStageExecutor {
        let provider = ExternalPDKStandardViewProcessProvider(
            configuration: configuration,
            stageID: stageID,
            runner: runner,
            cleanupOwner: cleanupOwner
        )
        return PDKStandardViewInspectionFlowStageExecutor(
            stageID: stageID,
            toolID: toolID,
            manifestInput: manifestInput,
            assetID: assetID,
            format: format,
            engine: LocalPDKManifestViewInspector(
                standardInspector: ExternalPDKStandardViewInspector(provider: provider)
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
                artifactID: "pdk-standard-view-manifest",
                kind: .technology,
                format: .json
            )
            let pdk = try await LocalPDKManifestLoader().loadExact(
                reference: manifestBinding.reference,
                at: manifestBinding.localLocator(),
                relativeTo: projectRoot,
                captureBudget: PDKSourceCapturePolicy.defaultBudget
            ).reference
            let request = PDKManifestViewInspectionRequest(
                runID: context.runID,
                inputs: [pdk.manifestLocator],
                pdk: pdk,
                assetID: assetID,
                format: format,
                projectRootPath: try context.xcircuiteProjectRoot().path(percentEncoded: false)
            )
            let result = try await engine.execute(request)
            try await XcircuiteCandidateStageInputConsumer()
                .recordConsumptionIfRequired(
                    of: [manifestBinding.reference] + result.artifacts,
                    stageID: stage.stageID,
                    context: context
                )
            try await context.checkCancellation()
            let artifact = try await support.persistResult(result, stageID: stageID, context: context)
            return support.stageResult(result: result, stageID: stageID, artifact: artifact)
        } catch let cancellationError as FlowRunCancellationError {
            throw cancellationError
        } catch {
            return support.failureResult(
                stageID: stageID,
                code: "PDK_STANDARD_VIEW_EXECUTION_ERROR",
                message: error.localizedDescription
            )
        }
    }
}
