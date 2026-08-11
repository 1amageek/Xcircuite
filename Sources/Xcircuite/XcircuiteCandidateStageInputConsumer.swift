import CircuiteFoundation
import DesignFlowKernel
import Foundation

struct XcircuiteCandidateStageInputConsumer: Sendable {
    func recordConsumptionIfRequired(
        of consumedInputs: [ArtifactReference],
        stageID: String,
        context: FlowExecutionContext
    ) async throws {
        let contextLogicalID = try XcircuiteCandidateVerificationContext.logicalID(
            for: stageID
        )
        let contextBindings = context.stageInputArtifacts.filter {
            $0.logicalID == contextLogicalID
        }
        guard !contextBindings.isEmpty else {
            return
        }
        guard contextBindings.count == 1, let contextBinding = contextBindings.first else {
            throw XcircuiteCandidateStageInputConsumptionError
                .contextArtifactCount(contextBindings.count)
        }
        let verificationContext: XcircuiteCandidateVerificationContext
        do {
            verificationContext = try await XcircuiteCandidateVerificationContextArtifactLoader(
                reader: XcircuiteFlowInfrastructureArtifactReader(
                    infrastructure: context.infrastructure
                )
            ).load(contextBinding)
        } catch let error {
            throw XcircuiteCandidateStageInputConsumptionError
                .contextArtifactInvalid(error)
        }
        guard verificationContext.runID == context.runID else {
            throw XcircuiteCandidateStageInputConsumptionError.runIDMismatch(
                expected: verificationContext.runID,
                actual: context.runID
            )
        }
        guard verificationContext.stageID == stageID else {
            throw XcircuiteCandidateStageInputConsumptionError.stageIDMismatch(
                expected: verificationContext.stageID,
                actual: stageID
            )
        }
        guard let stageExecutionAttemptID = context.stageExecutionAttemptID else {
            throw XcircuiteCandidateStageInputConsumptionError
                .missingStageExecutionAttemptID
        }
        let declaredInputs = context.stageInputArtifacts.filter {
            $0.logicalID != contextLogicalID
        }
        let declaredReferences = verificationContext.inputDeclarations.compactMap {
            declaration -> ArtifactReference? in
            guard case .artifact(let reference) = declaration else {
                return nil
            }
            return reference
        }
        guard declaredInputs.map(\.reference) == declaredReferences else {
            throw XcircuiteCandidateStageInputConsumptionError.declaredInputsMismatch
        }
        let resolvedInputs: [FlowArtifactBinding]
        do {
            resolvedInputs = try await XcircuiteCandidateVerificationInputResolver()
                .resolveForExecution(
                    declarations: verificationContext.inputDeclarations,
                    availableArtifacts: declaredInputs,
                    maximumArtifactByteCount: verificationContext
                        .maximumArtifactByteCount,
                    context: context
                )
        } catch let error {
            throw XcircuiteCandidateStageInputConsumptionError
                .inputResolutionFailed(error)
        }
        guard consumedInputs == resolvedInputs.map(\.reference) else {
            throw XcircuiteCandidateStageInputConsumptionError.consumedInputsMismatch
        }

        let receipt = XcircuiteCandidateInputConsumption(
            runID: context.runID,
            stageID: stageID,
            stageExecutionAttemptID: stageExecutionAttemptID,
            contextArtifact: contextBinding.reference,
            inputArtifacts: consumedInputs
        )
        let data: Data
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            data = try encoder.encode(receipt)
        } catch {
            throw XcircuiteCandidateStageInputConsumptionError
                .encodingFailed(String(describing: error))
        }
        _ = try await context.infrastructure.persistArtifact(
            content: data,
            logicalID: try XcircuiteCandidateVerificationContext.consumptionLogicalID(
                for: stageID
            ),
            relativePath: try Self.consumptionPath(
                runID: context.runID,
                stageID: stageID
            ),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .evidence,
                format: .json
            ),
            runID: context.runID,
            producer: nil,
            mode: .immutable
        )
    }

    static func consumptionPath(
        runID: String,
        stageID: String
    ) throws -> ArtifactRelativePath {
        try ArtifactRelativePath(segments: [
            ".xcircuite", "runs", runID, "stages", stageID,
            "evidence", "candidate-input-consumption.json",
        ])
    }
}
