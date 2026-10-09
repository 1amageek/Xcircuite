import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation
import PDKCore
import PDKProfileAdmission

struct ProfileExecutionArtifacts {
    func capture(_ admitted: AdmittedPDKProfile, profile: ProfileExecutionProfileRequest, stageID: String, context: FlowExecutionContext,
                 resources: any PDKAdmissionResourceAccounting) async throws -> [FlowArtifactBinding] {
        var bindings: [FlowArtifactBinding] = []
        do {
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
                bindings.append(binding)
                guard binding.reference == input.reference else { throw ProfileExecutionError.outputMismatch("retained input descriptor") }
            }
            return bindings
        } catch let error as FlowRunCancellationError { throw error }
        catch is CancellationError { throw CancellationError() }
        catch {
            throw ProfileExecutionFailure(stageID: stageID, phase: .inputPersistence, error: error, artifacts: bindings)
        }
    }
    func match(_ observation: ProfilePreparationObservation, projection: PDKStageProjection,
               stageID: String, context: FlowExecutionContext, resources: any PDKAdmissionResourceAccounting)
        async throws -> (preparation: FlowArtifactBinding, claim: PDKExecutionConsumptionClaim, artifact: FlowArtifactBinding, matched: PDKMatchedExecutionConsumption) {
        var phase = ProfileExecutionFailurePhase.preparationPersistence
        var bindings: [FlowArtifactBinding] = []
        do {
            try await context.checkCancellation()
            let preparation = try await context.persistJSONArtifact(observation, artifactID: "profile-preparation", stageID: stageID,
                fileName: "profile-preparation.json", role: .input, kind: .report, mode: .immutable)
            bindings.append(preparation)
            phase = .consumptionMatching
            let claim = try ProfileExecutionMatching().claim(projection: projection, observation: observation.observation,
                mappings: observation.mappings, evidence: preparation.reference, resources: resources)
            let matched = try matchPDKExecutionConsumption(claim, against: projection, observed: observation.observation, resources: resources)
            try await context.checkCancellation()
            phase = .claimPersistence
            let artifact = try await context.persistJSONArtifact(claim, artifactID: "profile-matched-inputs", stageID: stageID,
                fileName: "profile-matched-inputs.json", role: .input, kind: .report, mode: .immutable)
            bindings.append(artifact)
            return (preparation, claim, artifact, matched)
        } catch let error as FlowRunCancellationError { throw error }
        catch is CancellationError { throw CancellationError() }
        catch { throw ProfileExecutionFailure(stageID: stageID, phase: phase, error: error, artifacts: bindings) }
    }
    func result(stageID: String, artifacts: [FlowArtifactBinding], context: FlowExecutionContext) async throws -> FlowStageResult {
        let integrity = StageArtifactIntegrityGateBuilder().gate(for: artifacts, projectRoot: try context.xcircuiteProjectRoot())
        guard integrity.status == .passed else {
            let failure = ProfileExecutionFailure(stageID: stageID, phase: .integrityVerification,
                causes: integrity.diagnostics.map { .init($0.code, ["detail": $0.message]) }, artifacts: artifacts)
            var result = try await self.failure(stageID: stageID, error: failure, artifacts: artifacts,
                dispatched: true, phase: .integrityVerification, context: context)
            result.gates.append(integrity)
            return result
        }
        return FlowStageResult(stageID: stageID, status: .succeeded, diagnostics: [],
            gates: [FlowGateResult(gateID: stageID, status: .passed), integrity], artifacts: artifacts)
    }
    func failure(stageID: String, error: any Error, artifacts: [FlowArtifactBinding], dispatched: Bool,
                 phase: ProfileExecutionFailurePhase, context: FlowExecutionContext) async throws -> FlowStageResult {
        // A publication refusal must escape once, without a second attempt to write failure evidence.
        if let error = error as? ProfileFailurePublicationError { throw error }
        let failure = ProfileExecutionFailure(stageID: stageID, phase: phase, error: error)
        var retained = artifacts
        for binding in failure.artifacts where !retained.contains(binding) { retained.append(binding) }
        do {
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(failure)
            let digest = try SHA256ContentDigester().digest(data: data)
            retained.append(try await context.persistArtifact(data, artifactID: "profile-execution-failure", stageID: stageID,
                fileName: "profile-failure-\(digest.hexadecimalValue).json", kind: .report, format: .json, mode: .immutable))
        } catch let error as FlowRunCancellationError { throw error }
        catch is CancellationError { throw CancellationError() }
        catch {
            throw ProfileFailurePublicationError(primary: failure,
                publication: .init(stageID: stageID, phase: .failurePersistence, error: error))
        }
        let status: FlowStageStatus = dispatched ? .failed : .blocked
        let diagnostic = failure.diagnostic
        return FlowStageResult(stageID: stageID, status: status, diagnostics: [diagnostic],
            gates: [.init(gateID: stageID, status: dispatched ? .failed : .blocked, diagnostics: [diagnostic])], artifacts: retained)
    }
}
