import DesignFlowKernel
import CircuiteFoundation
import Foundation
import LogicEngineCore
import LogicEngineRuntime

public struct LogicSimulationFlowStageExecutor: FlowStageExecutor {
    public let stageID: String
    public let toolID: String
    private let requestInput: XcircuiteFlowInputReference
    private let injectedEngine: (any LogicSimulationExecuting)?
    private let support: LogicEngineStageExecutionSupport

    public init(
        stageID: String = "logic.simulate",
        toolID: String = "logic-simulation",
        requestInput: XcircuiteFlowInputReference,
        engine: (any LogicSimulationExecuting)? = nil
    ) {
        self.stageID = stageID
        self.toolID = toolID
        self.requestInput = requestInput
        self.injectedEngine = engine
        self.support = LogicEngineStageExecutionSupport()
    }

    public func execute(
        stage: FlowStageDefinition,
        context: FlowExecutionContext
    ) async throws -> FlowStageResult {
        do {
            try await context.checkCancellation()
            try support.validate(stage: stage, stageID: stageID, toolID: toolID)
            let requestBinding = try await requestInput.resolveArtifactReference(
                projectRoot: try context.xcircuiteProjectRoot(),
                runDirectory: try context.xcircuiteRunDirectory(),
                infrastructure: context.infrastructure,
                artifactID: "logic-simulation-request-source",
                kind: .request,
                format: .json
            )
            var request = try JSONDecoder().decode(
                LogicSimulationRequest.self,
                from: await context.infrastructure.loadArtifactContent(
                    for: requestBinding
                )
            )
            try request.validate()
            guard request.runID == context.runID else {
                return support.blocked(
                    stageID: stageID,
                    gateID: stageID,
                    code: "LOGIC_SIMULATION_RUN_ID_MISMATCH",
                    message: "Logic simulation request run ID does not match the flow run."
                )
            }
            let prerequisiteBindings = try await XcircuiteRunArtifactBindingResolver()
                .resolve(
                    references: request.inputs,
                    runID: context.runID,
                    infrastructure: context.infrastructure
                )
            try await XcircuiteCandidateStageInputConsumer()
                .recordConsumptionIfRequired(
                    of: [requestBinding.reference]
                        + prerequisiteBindings.map(\.reference),
                    stageID: stage.stageID,
                    context: context
                )
            let rawDirectory = try context.xcircuiteRunDirectory()
                .appending(path: "stages")
                .appending(path: stageID)
                .appending(path: "raw")
            request.artifactDirectory = rawDirectory.path(percentEncoded: false)
            let engine: any LogicSimulationExecuting
            if let injectedEngine {
                engine = injectedEngine
            } else {
                engine = NativeLogicSimulationEngine(
                    artifactStore: FileSystemLogicArtifactStore(
                        rootDirectory: try context.xcircuiteProjectRoot(),
                        defaultOutputDirectory: rawDirectory
                    )
                )
            }
            let result = try await engine.execute(request)
            try await context.checkCancellation()
            let resultArtifact = try await support.persistResult(
                result,
                fileName: "logic-simulation-result.json",
                artifactID: "logic-simulation-result",
                stageID: stageID,
                context: context,
                producer: result.provenance.producer,
                mode: .immutable
            )
            return try support.result(
                status: result.status,
                diagnostics: result.diagnostics,
                artifacts: support.logicArtifactBindings(
                    result.artifactBindings,
                    logicalIDsByReference: artifactLogicalIDs(for: result),
                    producer: result.provenance.producer,
                    context: context
                ),
                resultArtifact: resultArtifact,
                stageID: stageID,
                gateID: stageID,
                context: context
            )
        } catch let cancellationError as FlowRunCancellationError {
            throw cancellationError
        } catch {
            return support.failure(
                stageID: stageID,
                gateID: stageID,
                code: "LOGIC_SIMULATION_ADAPTER_ERROR",
                message: error.localizedDescription
            )
        }
    }

    private func artifactLogicalIDs(
        for result: LogicSimulationResult
    ) -> [ArtifactReference: String] {
        var logicalIDs: [ArtifactReference: String] = [:]
        for (index, binding) in result.artifactBindings.enumerated() {
            logicalIDs[binding.reference] = "logic-simulation-artifact-\(index)"
        }
        return logicalIDs
    }
}
