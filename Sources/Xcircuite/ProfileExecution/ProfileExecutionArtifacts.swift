import CircuiteFoundation
import DesignFlowKernel
import Foundation
import PDKCore
import PDKProfileAdmission

struct ProfileExecutionArtifacts {
    func capture(_ admitted: AdmittedPDKProfile, profile: ProfileExecutionProfileRequest, stageID: String, context: FlowExecutionContext,
                 resources: any PDKAdmissionResourceAccounting) async throws -> [FlowArtifactBinding] {
        var bindings: [FlowArtifactBinding] = []
        let inputs = [admitted.definitionSource, admitted.manifest.source] + admitted.sourceInputs.map(\.capture)
        for (index, input) in inputs.enumerated() {
            try await context.checkCancellation()
            if bindings.contains(where: { $0.reference == input.reference }) { continue }
            let reservation = try resources.reserve(.init(dimension: .temporaryBytes, amount: max(1, input.byteCount)))
            let bytes = input.withBytes { span in span.withUnsafeBufferPointer { Data(buffer: $0) } }
            let binding = try await context.persistArtifact(bytes, artifactID: "profile-input-\(index)", stageID: stageID,
                directory: "inputs", fileName: "profile-input-\(index).bin", role: input.reference.descriptor.role,
                kind: input.reference.descriptor.kind, format: input.reference.descriptor.format,
                producer: ([profile.definition, profile.manifest] + profile.sources.map(\.binding)).first { $0.reference == input.reference }?.producer, mode: .immutable)
            withExtendedLifetime(reservation) {}
            guard binding.reference == input.reference else { throw ProfileExecutionError.outputMismatch("retained input descriptor") }
            bindings.append(binding)
        }
        return bindings
    }
    func match(_ observation: ProfilePreparationObservation, projection: PDKStageProjection,
               stageID: String, context: FlowExecutionContext, resources: any PDKAdmissionResourceAccounting)
        async throws -> (preparation: FlowArtifactBinding, claim: PDKExecutionConsumptionClaim, artifact: FlowArtifactBinding, matched: PDKMatchedExecutionConsumption) {
        try await context.checkCancellation()
        let preparation = try await context.persistJSONArtifact(observation, artifactID: "profile-preparation", stageID: stageID,
            fileName: "profile-preparation.json", role: .input, kind: .report, mode: .immutable)
        let claim = try ProfileExecutionMatching().claim(projection: projection, observation: observation.observation,
            mappings: observation.mappings, evidence: preparation.reference, resources: resources)
        let matched = try matchPDKExecutionConsumption(claim, against: projection, observed: observation.observation, resources: resources)
        try await context.checkCancellation()
        let artifact = try await context.persistJSONArtifact(claim, artifactID: "profile-matched-inputs", stageID: stageID,
            fileName: "profile-matched-inputs.json", role: .input, kind: .report, mode: .immutable)
        return (preparation, claim, artifact, matched)
    }
    func result(stageID: String, artifacts: [FlowArtifactBinding], context: FlowExecutionContext) throws -> FlowStageResult {
        let integrity = StageArtifactIntegrityGateBuilder().gate(for: artifacts, projectRoot: try context.xcircuiteProjectRoot())
        return FlowStageResult(stageID: stageID, status: integrity.status == .passed ? .succeeded : .failed,
            diagnostics: integrity.diagnostics, gates: [FlowGateResult(gateID: stageID, status: .passed), integrity], artifacts: artifacts)
    }
    func failure(stageID: String, error: any Error, artifacts: [FlowArtifactBinding], dispatched: Bool) -> FlowStageResult {
        let status: FlowStageStatus = dispatched ? .failed : .blocked
        let diagnostic = FlowDiagnostic(severity: .error, code: "PROFILE_EXECUTION_REFUSED", message: String(reflecting: error))
        return FlowStageResult(stageID: stageID, status: status, diagnostics: [diagnostic],
            gates: [.init(gateID: stageID, status: .blocked, diagnostics: [diagnostic])], artifacts: artifacts)
    }
}
