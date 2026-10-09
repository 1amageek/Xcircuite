import DesignFlowKernel
import Foundation
import PDKProfileAdmission
import STAEngine
import TimingCore

public struct ProfileSTAFlowStageExecutor: FlowStageExecutor, ProfileExecutionResuming {
    public let stageID: String
    public let toolID: String
    public let requestInput: XcircuiteFlowInputReference
    private let workspaceSession: XcircuiteWorkspaceSession?
    private let preparing: (any STAExecutionPreparing)?
    private let executing: (any STAPreparedExecuting)?
    public init(stageID: String, toolID: String = "native-sta", requestInput: XcircuiteFlowInputReference,
                workspaceSession: XcircuiteWorkspaceSession? = nil,
                preparing: (any STAExecutionPreparing)? = nil, executing: (any STAPreparedExecuting)? = nil) {
        self.stageID = stageID; self.toolID = toolID; self.requestInput = requestInput; self.workspaceSession = workspaceSession
        self.preparing = preparing; self.executing = executing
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
            let (request, source, bytes) = try await ProfileExecutionRequestLoading().load(ProfileSTARequest.self, input: requestInput, context: context)
            guard request.request.runID == context.runID else { throw ProfileExecutionError.invalidRequest("STA runID") }
            let engine = NativeSTAEngine(workspaceRoot: try context.xcircuiteProjectRoot())
            let preparation = try preparation(context: context, engine: engine)
            phase = .preparation
            let prepared = try await ProfileExecutionCancellation().execute(context: context) {
                try await preparation.prepare(request, stageID: stageID)
            }
            defer { prepared.resources.close() }
            phase = .inputPersistence
            let requestArtifact = try await ProfileExecutionRequestLoading().retain(source, data: bytes, stageID: stageID, context: context)
            artifacts.append(requestArtifact)
            artifacts += try await persistence.capture(prepared.admitted, profile: request.profile, stageID: stageID, context: context, resources: prepared.resources)
            for (index, input) in request.request.artifactBindings.enumerated() where !artifacts.contains(where: { $0.reference == input.reference }) {
                guard let bytes = prepared.capturedInputs[input.reference] else { throw ProfileExecutionError.outputMismatch("captured timing input") }
                let retained = try await context.persistArtifact(bytes, artifactID: "sta-input-\(index)", stageID: stageID,
                    directory: "inputs", fileName: "sta-input-\(index).bin", role: input.reference.descriptor.role,
                    kind: input.reference.descriptor.kind, format: input.reference.descriptor.format, mode: .immutable)
                guard retained.reference == input.reference else { throw ProfileExecutionError.outputMismatch("retained STA input") }
                artifacts.append(retained)
            }
            phase = .consumptionMatching
            let match = try await persistence.match(prepared.observation, projection: prepared.projection,
                stageID: stageID, context: context, resources: prepared.resources)
            artifacts += [match.preparation, match.artifact]
            try await context.checkCancellation()
            let executing: any STAPreparedExecuting = self.executing ?? engine
            dispatched = true
            phase = .numericalExecution
            let output = try await ProfileExecutionCancellation().execute(context: context) { try await executing.execute(prepared.domain) }
            try await context.checkCancellation()
            phase = .outputValidation
            guard output.status == .completed, output.runID == context.runID,
                  output.inputBindings.map(\.reference) == prepared.domain.inputReferences,
                  output.evidence.provenance.inputs == prepared.domain.inputReferences,
                  output.payload.effectiveConfiguration == prepared.domain.effectiveConfiguration,
                  output.payload.characterization == prepared.domain.characterization,
                  output.payload.libraryConsumption == prepared.domain.libraryConsumption,
                  output.payload.processSelection == prepared.domain.processSelection else {
                throw ProfileExecutionError.outputMismatch("STA actual input/configuration/selection/completion")
            }
            phase = .outputPersistence
            let result = try await context.persistJSONArtifact(output, artifactID: "profile-sta-result", stageID: stageID,
                fileName: "profile-sta-result.json", producer: output.evidence.provenance.producer, mode: .immutable)
            artifacts.append(result)
            let record = ProfileExecutionRecord(schemaVersion: 1, stageID: stageID, requestReference: requestArtifact.reference,
                preparation: prepared.observation, preparationReference: match.preparation.reference, claim: match.claim,
                claimReference: match.artifact.reference, bindingIdentity: match.matched.bindingIdentity, resultReference: result.reference, completed: true)
            phase = .recordPersistence
            artifacts.append(try await context.persistJSONArtifact(record, artifactID: "profile-execution-record", stageID: stageID,
                fileName: "profile-execution-record.json", producer: output.evidence.provenance.producer, mode: .immutable))
            withExtendedLifetime((prepared, match.matched)) {}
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
        let (request, _, _) = try await ProfileExecutionRequestLoading().load(ProfileSTARequest.self, input: requestInput, context: context)
        let original = try JSONDecoder().decode(ProfileSTARequest.self,
            from: await store.verifiedData(for: stage.artifacts.first { $0.reference == record.requestReference }!))
        guard request.profile.database == original.profile.database else { throw ProfileExecutionError.resumeMismatch("authoritative DB scope") }
        let engine = NativeSTAEngine(workspaceRoot: try context.xcircuiteProjectRoot())
        let prepared = try await preparation(context: context, engine: engine).prepare(request, stageID: stageID)
        defer { prepared.resources.close() }
        guard prepared.observation == record.preparation else { throw ProfileExecutionError.resumeMismatch("fresh STA preparation") }
        let matched = try matchPDKExecutionConsumption(record.claim, against: prepared.projection,
            observed: prepared.observation.observation, resources: prepared.resources)
        guard matched.bindingIdentity == record.bindingIdentity else { throw ProfileExecutionError.resumeMismatch("fresh execution binding") }
    }
    private func preparation(context: FlowExecutionContext, engine: NativeSTAEngine) throws -> ProfileSTAPreparation {
        .init(projectRoot: try context.xcircuiteProjectRoot(), workspaceSession: workspaceSession, preparing: preparing ?? engine)
    }
}
