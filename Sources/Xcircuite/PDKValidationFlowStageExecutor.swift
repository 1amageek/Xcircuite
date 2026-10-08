import DesignFlowKernel
import Foundation
import PDKCore
import PDKDiscovery
import PDKSourceCapture
import PDKValidation

public struct PDKValidationFlowStageExecutor: FlowStageExecutor {
    public let stageID: String
    public let toolID: String
    private let manifestInput: XcircuiteFlowInputReference
    private let requiredAssetRoles: [PDKAssetRole]
    private let requiredCornerIDs: [String]
    private let requireAssetIdentity: Bool
    private let validateCrossViews: Bool
    private let engine: any PDKValidating
    private let support: PDKStageExecutionSupport

    public init(
        stageID: String = "pdk.validate",
        toolID: String = "pdk-validation",
        manifestInput: XcircuiteFlowInputReference,
        requiredAssetRoles: [PDKAssetRole] = [],
        requiredCornerIDs: [String] = [],
        requireAssetIdentity: Bool = false,
        validateCrossViews: Bool = true,
        engine: any PDKValidating
    ) {
        self.stageID = stageID
        self.toolID = toolID
        self.manifestInput = manifestInput
        self.requiredAssetRoles = requiredAssetRoles
        self.requiredCornerIDs = requiredCornerIDs
        self.requireAssetIdentity = requireAssetIdentity
        self.validateCrossViews = validateCrossViews
        self.engine = engine
        self.support = PDKStageExecutionSupport()
    }

    public static func local(
        stageID: String = "pdk.validate",
        manifestInput: XcircuiteFlowInputReference,
        requiredAssetRoles: [PDKAssetRole] = [],
        requiredCornerIDs: [String] = [],
        requireAssetIdentity: Bool = false,
        validateCrossViews: Bool = true
    ) -> PDKValidationFlowStageExecutor {
        PDKValidationFlowStageExecutor(
            stageID: stageID,
            manifestInput: manifestInput,
            requiredAssetRoles: requiredAssetRoles,
            requiredCornerIDs: requiredCornerIDs,
            requireAssetIdentity: requireAssetIdentity,
            validateCrossViews: validateCrossViews,
            engine: LocalPDKValidator()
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
                artifactID: "pdk-validation-manifest",
                kind: .technology,
                format: .json
            )
            let pdk = try await LocalPDKManifestLoader().loadExact(
                reference: manifestBinding.reference,
                at: manifestBinding.localLocator(),
                relativeTo: projectRoot,
                captureBudget: PDKSourceCapturePolicy.defaultBudget
            ).reference
            let request = PDKValidationRequest(
                runID: context.runID,
                inputs: [pdk.manifestLocator],
                pdk: pdk,
                requiredAssetRoles: requiredAssetRoles,
                requiredCornerIDs: requiredCornerIDs,
                requireAssetIdentity: requireAssetIdentity,
                validateCrossViews: validateCrossViews,
                projectRootPath: projectRoot.path(percentEncoded: false)
            )
            let result = try await engine.execute(request)
            try await XcircuiteCandidateStageInputConsumer()
                .recordConsumptionIfRequired(
                    of: result.provenance.inputs,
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
                code: "PDK_VALIDATION_EXECUTION_ERROR",
                message: error.localizedDescription
            )
        }
    }
}
