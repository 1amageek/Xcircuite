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
    private let acceptancePolicy: LogicSimulationAcceptancePolicy
    private let support: LogicEngineStageExecutionSupport

    public init(
        stageID: String = "logic.simulate",
        toolID: String = "logic-simulation",
        requestInput: XcircuiteFlowInputReference,
        engine: (any LogicSimulationExecuting)? = nil,
        acceptancePolicy: LogicSimulationAcceptancePolicy = .requirePassed
    ) {
        self.stageID = stageID
        self.toolID = toolID
        self.requestInput = requestInput
        self.injectedEngine = engine
        self.acceptancePolicy = acceptancePolicy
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
            try await XcircuiteCandidateStageInputConsumer().recordConsumptionIfRequired(
                of: [requestBinding.reference] + prerequisiteBindings.map(\.reference),
                stageID: stage.stageID, context: context)
            let rawDirectory = try context.xcircuiteRunDirectory()
                .appending(path: "stages")
                .appending(path: stageID)
                .appending(path: "raw")
            request.artifactDirectory = rawDirectory.path(percentEncoded: false)
            let artifactStore = FileSystemLogicArtifactStore(
                rootDirectory: try context.xcircuiteProjectRoot(),
                defaultOutputDirectory: rawDirectory
            )
            let checkedEngine = NativeLogicSimulationEngine(artifactStore: artifactStore)
            let engine: any LogicSimulationExecuting
            if let injectedEngine {
                engine = injectedEngine
            } else {
                engine = checkedEngine
            }
            let result = try await engine.execute(request)
            try await context.checkCancellation()
            let checked = try await checkedEngine.load(result.acceptance, expectedRequest: request, limits: request.limits)
            let observations = try JSONDecoder().decode([LogicSimulationObservationRecord].self,
                from: artifactStore.read(checked.observations))
            guard result.runID == request.runID, result.status == .completed,
                  result.schemaVersion == LogicSimulationRequest.currentSchemaVersion,
                  result.provenance.inputs == checked.operationalInputs,
                  checked.operationalInputBindings.map(\.reference) == checked.operationalInputs,
                  result.provenance.producer == checked.producer,
                  result.assessment == checked.assessment, result.observations == observations,
                  result.artifactBindings == [checked.request, checked.observations, result.acceptance],
                  result.evidence.artifacts == result.artifacts else {
                return support.failure(stageID: stageID, gateID: stageID,
                    code: "LOGIC_SIMULATION_ACCEPTANCE_MISMATCH",
                    message: "Simulation result differs from independently replayed acceptance.")
            }
            let checkedInputs = try checked.operationalInputBindings.enumerated().map { index, binding in
                try binding.flowConsumedArtifactBinding(logicalID: "logic-simulation-consumed-input-\(index)",
                    projectRoot: context.xcircuiteProjectRoot(), outputRoot: rawDirectory)
            }
            let resolvedInputs = try await XcircuiteRunArtifactBindingResolver().resolve(
                references: checked.operationalInputs, runID: context.runID, infrastructure: context.infrastructure,
                additionalAvailableArtifacts: checkedInputs)
            let newInputs = resolvedInputs.filter { checkedInputs.contains($0) }
            let resultArtifact = try await support.persistResult(
                result,
                fileName: "logic-simulation-result.json",
                artifactID: "logic-simulation-result",
                stageID: stageID,
                context: context,
                producer: result.provenance.producer,
                mode: .immutable
            )
            var flowResult = try support.result(
                status: result.status,
                diagnostics: result.diagnostics,
                artifacts: support.logicArtifactBindings(
                    result.artifactBindings,
                    logicalIDsByReference: artifactLogicalIDs(for: result),
                    producer: result.provenance.producer,
                    context: context
                ) + newInputs,
                resultArtifact: resultArtifact,
                stageID: stageID,
                gateID: stageID + ".execution",
                context: context
            )
            guard flowResult.status == .succeeded else { return flowResult }
            switch checked.assessment.status {
            case .passed:
                flowResult.gates.append(FlowGateResult(gateID: stageID + ".specification", status: .passed))
            case .failed:
                let diagnostics = checked.assessment.violations.map { violation in
                    FlowDiagnostic(severity: .error, code: "LOGIC_SIMULATION_ASSERTION_FAILED",
                        message: "Assertion \(violation.assertionID): \(violation.reason.rawValue); observation \(violation.observationIndex), port \(violation.portIndex), expected \(violation.expectedValue), actual \(violation.actualValue ?? "missing").")
                }
                flowResult.status = .failed
                flowResult.diagnostics += diagnostics
                flowResult.gates.append(FlowGateResult(gateID: stageID + ".specification", status: .failed, diagnostics: diagnostics))
            case .unassessed:
                let diagnostic = FlowDiagnostic(severity: acceptancePolicy == .requirePassed ? .error : .warning,
                    code: "LOGIC_SIMULATION_UNASSESSED", message: "Simulation completed without an independent specification assessment.")
                flowResult.diagnostics.append(diagnostic)
                if acceptancePolicy == .requirePassed {
                    flowResult.status = .blocked
                    flowResult.gates.append(FlowGateResult(gateID: stageID + ".specification", status: .blocked, diagnostics: [diagnostic]))
                }
            }
            return flowResult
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
