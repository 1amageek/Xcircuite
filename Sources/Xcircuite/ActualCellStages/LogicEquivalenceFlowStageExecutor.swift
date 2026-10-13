import CircuiteFoundation
import DesignFlowKernel
import Foundation
import LogicEngineCore
import LogicEngineRuntime

public struct LogicEquivalenceFlowStageExecutor: FlowStageExecutor {
    public let stageID: String
    public let toolID: String
    private let requestInput: XcircuiteFlowInputReference
    private let injectedLoader: (any LogicSynthesisArtifactLoading)?
    private let support = LogicEngineStageExecutionSupport()

    public init(stageID: String = "logic.equivalence", toolID: String = "native-rtl-verification",
                requestInput: XcircuiteFlowInputReference, loader: (any LogicSynthesisArtifactLoading)? = nil) {
        self.stageID = stageID; self.toolID = toolID; self.requestInput = requestInput; injectedLoader = loader
    }

    public func execute(stage: FlowStageDefinition, context: FlowExecutionContext) async throws -> FlowStageResult {
        do {
            try await context.checkCancellation()
            try support.validate(stage: stage, stageID: stageID, toolID: toolID)
            let requestBinding = try await requestInput.resolveArtifactReference(
                projectRoot: context.xcircuiteProjectRoot(), runDirectory: context.xcircuiteRunDirectory(),
                infrastructure: context.infrastructure, artifactID: "logic-equivalence-request-source", kind: .request, format: .json)
            let request = try JSONDecoder().decode(LogicEquivalenceRequest.self,
                from: await context.infrastructure.loadArtifactContent(for: requestBinding))
            guard request.schemaVersion == LogicEquivalenceRequest.currentSchemaVersion, request.runID == context.runID else {
                return support.blocked(stageID: stageID, gateID: stageID, code: "LOGIC_EQUIVALENCE_REQUEST_MISMATCH",
                                       message: "Checked equivalence requires a v3 request for this run.")
            }
            let loader: any LogicSynthesisArtifactLoading
            if let injectedLoader { loader = injectedLoader }
            else { loader = NativeLogicSynthesisEngine(artifactStore: FileSystemLogicArtifactStore(rootDirectory: try context.xcircuiteProjectRoot())) }
            let verified = try await loader.load(request.receipt, limits: request.limits)
            var inputs = [requestBinding.reference, request.receipt.reference]
            for reference in verified.request.inputs + verified.receipt.artifacts.map(\.reference) where !inputs.contains(reference) {
                inputs.append(reference)
            }
            _ = try await XcircuiteRunArtifactBindingResolver().resolve(references: Array(inputs.dropFirst()), runID: context.runID,
                                                                        infrastructure: context.infrastructure)
            try await XcircuiteCandidateStageInputConsumer().recordConsumptionIfRequired(
                of: inputs, stageID: stage.stageID, context: context)
            try await context.checkCancellation()
            let observation = ActualCellEquivalenceObservation(runID: context.runID, receipt: request.receipt,
                proof: verified.receipt.proof, proofKind: verified.receipt.proofKind)
            let result = try await support.persistResult(observation, fileName: "logic-equivalence-result.json",
                artifactID: "logic-equivalence-result", stageID: stageID, context: context,
                producer: verified.receipt.producer, mode: .immutable)
            return try support.result(status: .completed, diagnostics: [], artifacts: [], resultArtifact: result,
                                      stageID: stageID, gateID: stageID, context: context)
        } catch let cancellation as FlowRunCancellationError { throw cancellation }
        catch { return support.failure(stageID: stageID, gateID: stageID, code: "LOGIC_EQUIVALENCE_ADAPTER_ERROR",
                                       message: error.localizedDescription) }
    }
}
