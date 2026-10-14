import CircuiteFoundation
import CoreSpice
import CoreSpiceIO
import DesignFlowKernel
import Foundation
import PDKCore
import PDKProfileAdmission

public struct ProfileSimulationFlowStageExecutor: FlowStageExecutor, ProfileExecutionResuming {
    public let stageID: String
    public let toolID: String
    public let requestInput: XcircuiteFlowInputReference
    private let workspaceSession: XcircuiteWorkspaceSession?
    private let preparing: any SPICESimulationPreparing
    private let nativePreparing: any SPICENativePreparing
    private let executing: any SPICENativeExecuting
    public init(stageID: String, toolID: String = "corespice", requestInput: XcircuiteFlowInputReference,
                workspaceSession: XcircuiteWorkspaceSession? = nil,
                preparing: any SPICESimulationPreparing = SPICESimulationPreparer(),
                nativePreparing: any SPICENativePreparing = SPICENativeSimulation(),
                executing: any SPICENativeExecuting = SPICENativeSimulation()) {
        self.stageID = stageID; self.toolID = toolID; self.requestInput = requestInput; self.workspaceSession = workspaceSession
        self.preparing = preparing; self.nativePreparing = nativePreparing; self.executing = executing
    }
    public func execute(stage: FlowStageDefinition, context: FlowExecutionContext) async throws -> FlowStageResult {
        var artifacts: [FlowArtifactBinding] = []
        var dispatched = false
        var phase = ProfileExecutionFailurePhase.requestLoading
        let persistence = ProfileExecutionArtifacts()
        do {
            guard stage.stageID == stageID else { throw ProfileExecutionError.invalidRequest("stageID") }
            try await context.checkCancellation()
            let candidateID = try XcircuiteCandidateVerificationContext.logicalID(for: stageID)
            guard !context.stageInputArtifacts.contains(where: { $0.logicalID == candidateID }) else {
                throw ProfileExecutionError.unsupportedScope("Profile stages do not rebind canonical candidate inputs")
            }
            let (request, source, bytes) = try await ProfileExecutionRequestLoading().load(ProfileSimulationRequest.self, input: requestInput, context: context)
            let preparation = try preparation(context: context)
            phase = .preparation
            let prepared = try await ProfileExecutionCancellation().execute(context: context) {
                try await preparation.prepare(request, stageID: stageID)
            }
            defer { prepared.resources.close() }
            phase = .inputPersistence
            let requestArtifact = try await ProfileExecutionRequestLoading().retain(source, data: bytes, stageID: stageID, context: context)
            artifacts.append(requestArtifact)
            artifacts += try await persistence.capture(prepared.admitted, profile: request.profile, stageID: stageID, context: context, resources: prepared.resources)
            for (index, input) in prepared.record.input.sources.enumerated() {
                if artifacts.contains(where: { $0.reference == input.binding.reference }) { continue }
                let retained = try await context.persistArtifact(input.bytes, artifactID: "simulation-input-\(index)", stageID: stageID,
                    directory: "inputs", fileName: "simulation-input-\(index).sp", role: input.binding.reference.descriptor.role,
                    kind: input.binding.reference.descriptor.kind, format: input.binding.reference.descriptor.format,
                    producer: request.circuit.binding.reference == input.binding.reference ? request.circuit.binding.producer : nil, mode: .immutable)
                guard retained.reference == input.binding.reference else { throw ProfileExecutionError.outputMismatch("retained full simulation input") }
                artifacts.append(retained)
            }
            phase = .consumptionMatching
            let match = try await persistence.match(prepared.observation, projection: prepared.projection,
                stageID: stageID, context: context, resources: prepared.resources)
            artifacts += [match.preparation, match.artifact]
            try await context.checkCancellation()
            let executing = self.executing
            dispatched = true
            phase = .numericalExecution
            let cancellation = CancellationToken()
            let output = try await ProfileExecutionCancellation().execute(context: context, onCancel: { cancellation.cancel() }) {
                try await executing.execute(try prepared.domain.take(), cancellation: cancellation)
            }
            try await context.checkCancellation()
            phase = .outputValidation
            guard output.sourceInputIdentity == prepared.record.input.sourceInputIdentity,
                  output.configurationIdentity == prepared.record.configurationIdentity,
                  output.waveform.pointCount > 0,
                  output.executedModels.count == prepared.record.input.circuit.instances.count,
                  output.executedModels.allSatisfy({ $0.completedPointCount == output.waveform.pointCount }) else {
                throw ProfileExecutionError.outputMismatch("native full inputs/configuration/completion")
            }
            if case .transient(let config) = prepared.record.input.configuration.analysis,
               output.waveform.sweepValues.last != config.stopTime { throw ProfileExecutionError.outputMismatch("actual transient schedule") }
            let producer = try XcircuiteRuntimeProducerIdentity.current()
            phase = .outputPersistence
            let waveform = try await context.persistArtifact(Data(SimulationWaveformCSVExporter().csv(from: output.waveform).utf8),
                artifactID: "profile-simulation-waveform", stageID: stageID, fileName: "profile-waveform.csv",
                kind: .waveform, format: .csv, producer: producer, mode: .immutable)
            artifacts.append(waveform)
            let receipt = ProfileSimulationOutput(schemaVersion: 1, executionInputIdentity: output.sourceInputIdentity,
                configurationIdentity: output.configurationIdentity, inputs: prepared.observation.inputs,
                schedule: output.waveform.sweepValues, pointCount: output.waveform.pointCount,
                models: try output.executedModels.map { model in
                    let modelName: String?
                    let declarationID: String?
                    if let receipt = model.mosPreparation {
                        let resolved = receipt.identity.resolved
                        modelName = resolved.symbolNames[Int(resolved.selectedName.rawValue)]
                        declarationID = try prepared.record.input.lowered.compiled.modelOrigin(for: resolved)?.declarationID
                    } else if let receipt = model.diodePreparation {
                        let resolved = receipt.identity.resolved
                        modelName = try prepared.record.input.lowered.compiled.modelName(for: resolved)
                        declarationID = try prepared.record.input.lowered.compiled.modelOrigin(for: resolved)?.declarationID
                    } else {
                        modelName = model.model?.name
                        declarationID = model.model?.declarationID
                    }
                    return .init(instanceName: model.instanceName, deviceType: model.deviceType,
                        modelName: modelName, modelDeclarationID: declarationID,
                        completedPointCount: model.completedPointCount)
                },
                statistics: output.statistics, completed: true)
            let result = try await context.persistJSONArtifact(receipt, artifactID: "profile-simulation-result", stageID: stageID,
                fileName: "profile-simulation-result.json", producer: producer, mode: .immutable)
            artifacts.append(result)
            let record = ProfileExecutionRecord(schemaVersion: 1, stageID: stageID, requestReference: requestArtifact.reference,
                preparation: prepared.observation, preparationReference: match.preparation.reference, claim: match.claim,
                claimReference: match.artifact.reference, bindingIdentity: match.matched.bindingIdentity, resultReference: result.reference, completed: true)
            phase = .recordPersistence
            artifacts.append(try await context.persistJSONArtifact(record, artifactID: "profile-execution-record", stageID: stageID,
                fileName: "profile-execution-record.json", producer: producer, mode: .immutable))
            withExtendedLifetime((prepared, match.matched, output)) {}
            phase = .integrityVerification
            return try await persistence.result(stageID: stageID, artifacts: artifacts, context: context)
        } catch let error as FlowRunCancellationError { throw error }
        catch is CancellationError { throw CancellationError() }
        catch {
            try Task.checkCancellation()
            return try await persistence.failure(stageID: stageID, error: error, artifacts: artifacts,
                dispatched: dispatched, phase: phase, context: context)
        }
    }
    func verifyReuse(stage: FlowStageResult, context: FlowExecutionContext, store: XcircuiteWorkspaceStore) async throws {
        let record = try await ProfileExecutionRequestLoading().record(stage: stage, store: store)
        let (request, _, _) = try await ProfileExecutionRequestLoading().load(ProfileSimulationRequest.self, input: requestInput, context: context)
        let original = try JSONDecoder().decode(ProfileSimulationRequest.self,
            from: await store.verifiedData(for: stage.artifacts.first { $0.reference == record.requestReference }!))
        guard request.profile.database == original.profile.database else { throw ProfileExecutionError.resumeMismatch("authoritative DB scope") }
        let prepared = try await preparation(context: context).prepare(request, stageID: stageID)
        defer { prepared.resources.close() }
        guard prepared.observation == record.preparation else { throw ProfileExecutionError.resumeMismatch("fresh simulation preparation") }
        let matched = try matchPDKExecutionConsumption(record.claim, against: prepared.projection,
            observed: prepared.observation.observation, resources: prepared.resources)
        guard matched.bindingIdentity == record.bindingIdentity else { throw ProfileExecutionError.resumeMismatch("fresh execution binding") }
    }
    private func preparation(context: FlowExecutionContext) throws -> ProfileSPICEPreparation {
        .init(projectRoot: try context.xcircuiteProjectRoot(), workspaceSession: workspaceSession,
              preparing: preparing, nativePreparing: nativePreparing)
    }
}
