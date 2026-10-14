import CircuiteFoundation
import DesignFlowKernel
import Foundation

struct XcircuiteCandidateAttestingFlowStageExecutor: FlowStageExecutor, FlowStageApprovalValidating {
    let wrapped: any FlowStageExecutor
    let producer: ProducerIdentity

    var stageID: String { wrapped.stageID }
    var toolID: String { wrapped.toolID }

    func validateApproval(
        _ approval: FlowApprovalRecord,
        reviewedResult: FlowStageResult,
        context: FlowExecutionContext
    ) async throws -> [FlowDiagnostic] {
        guard let validator = wrapped as? any FlowStageApprovalValidating else {
            return []
        }
        return try await validator.validateApproval(
            approval,
            reviewedResult: reviewedResult,
            context: context
        )
    }

    func execute(
        stage: FlowStageDefinition,
        context: FlowExecutionContext
    ) async throws -> FlowStageResult {
        let contextLogicalID = try XcircuiteCandidateVerificationContext.logicalID(
            for: stageID
        )
        let contextBindings = context.stageInputArtifacts.filter {
            $0.logicalID == contextLogicalID
        }
        guard !contextBindings.isEmpty else {
            return try await wrapped.execute(stage: stage, context: context)
        }
        guard contextBindings.count == 1, let contextBinding = contextBindings.first else {
            throw XcircuiteCandidateAttestingFlowStageExecutorError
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
            throw XcircuiteCandidateAttestingFlowStageExecutorError
                .contextArtifactInvalid(error)
        }
        guard verificationContext.runID == context.runID else {
            throw XcircuiteCandidateAttestingFlowStageExecutorError.contextRunIDMismatch(
                expected: verificationContext.runID,
                actual: context.runID
            )
        }
        guard verificationContext.stageID == stageID else {
            throw XcircuiteCandidateAttestingFlowStageExecutorError.contextStageIDMismatch(
                expected: verificationContext.stageID,
                actual: stageID
            )
        }
        guard let stageExecutionAttemptID = context.stageExecutionAttemptID else {
            throw XcircuiteCandidateAttestingFlowStageExecutorError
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
            throw XcircuiteCandidateAttestingFlowStageExecutorError.declaredInputsMismatch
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
            throw XcircuiteCandidateAttestingFlowStageExecutorError
                .inputResolutionFailed(error)
        }

        var result = try await wrapped.execute(stage: stage, context: context)
        guard result.status == .succeeded else {
            return result
        }
        let consumptionLogicalID = try XcircuiteCandidateVerificationContext
            .consumptionLogicalID(for: stageID)
        if let duplicate = result.artifacts.first(where: {
            $0.logicalID == verificationContext.attestationLogicalID
                || $0.logicalID == consumptionLogicalID
        }) {
            throw XcircuiteCandidateAttestingFlowStageExecutorError
                .outputLogicalIDAlreadyExists(duplicate.logicalID)
        }

        let consumptionPath = try XcircuiteCandidateStageInputConsumer.consumptionPath(
            runID: context.runID,
            stageID: stageID
        )
        guard let consumptionData = try await context.infrastructure.loadArtifactContent(
            at: consumptionPath
        ) else {
            throw XcircuiteCandidateAttestingFlowStageExecutorError
                .consumptionEvidenceMissing
        }
        guard UInt64(consumptionData.count) <= verificationContext.maximumArtifactByteCount else {
            throw XcircuiteCandidateAttestingFlowStageExecutorError
                .consumptionEvidenceTooLarge(
                    actual: consumptionData.count,
                    maximum: verificationContext.maximumArtifactByteCount
                )
        }
        let consumption: XcircuiteCandidateInputConsumption
        do {
            consumption = try JSONDecoder().decode(
                XcircuiteCandidateInputConsumption.self,
                from: consumptionData
            )
        } catch {
            throw XcircuiteCandidateAttestingFlowStageExecutorError
                .consumptionEvidenceInvalid(String(describing: error))
        }
        guard consumption.schemaVersion == XcircuiteCandidateInputConsumption.currentSchemaVersion,
              consumption.runID == context.runID,
              consumption.stageID == stageID,
              consumption.stageExecutionAttemptID == stageExecutionAttemptID,
              consumption.contextArtifact == contextBinding.reference,
              consumption.inputArtifacts == resolvedInputs.map(\.reference) else {
            throw XcircuiteCandidateAttestingFlowStageExecutorError
                .consumptionEvidenceMismatch
        }
        let consumptionBinding = try await context.infrastructure.persistArtifact(
            content: consumptionData,
            logicalID: consumptionLogicalID,
            relativePath: consumptionPath,
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .evidence,
                format: .json
            ),
            runID: context.runID,
            producer: nil,
            mode: .immutable
        )

        let canonicalResults = result.artifacts.filter {
            $0.logicalID == verificationContext.canonicalResultLogicalID
        }
        guard canonicalResults.count == 1, let canonicalResult = canonicalResults.first else {
            throw XcircuiteCandidateAttestingFlowStageExecutorError.canonicalResultCount(
                logicalID: verificationContext.canonicalResultLogicalID,
                count: canonicalResults.count
            )
        }
        let rawEvidence = result.artifacts.filter {
            $0.role == .output
                && $0.logicalID != verificationContext.canonicalResultLogicalID
        } + [consumptionBinding]
        let outputs = [canonicalResult] + rawEvidence
        let duplicateLogicalIDs = Dictionary(grouping: outputs, by: \.reference)
            .values
            .filter { $0.count > 1 }
            .flatMap { $0.map(\.logicalID) }
            .sorted()
        guard duplicateLogicalIDs.isEmpty else {
            throw XcircuiteCandidateAttestingFlowStageExecutorError
                .duplicateOutputArtifacts(duplicateLogicalIDs)
        }
        let attestation = try FlowCandidateStageAttestation.contentAddressed(
            runID: context.runID,
            stageID: stageID,
            evidenceType: verificationContext.evidenceType,
            candidateRevision: verificationContext.candidateRevision,
            semanticGraphDigest: verificationContext.semanticGraphDigest,
            commitReceipt: verificationContext.commitReceipt,
            result: canonicalResult.reference,
            rawEvidence: rawEvidence.map(\.reference),
            inputArtifacts: consumption.inputArtifacts,
            status: result.status
        )
        try FlowCandidateStageAttestationValidator().validate(attestation)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let attestationBinding = try await context.infrastructure.persistArtifact(
            content: encoder.encode(attestation),
            logicalID: verificationContext.attestationLogicalID,
            relativePath: try ArtifactRelativePath(segments: [
                ".xcircuite", "runs", context.runID, "stages", stageID,
                "evidence", "candidate-stage-attestation.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .evidence,
                format: .json
            ),
            runID: context.runID,
            producer: producer,
            mode: .immutable
        )
        result.artifacts.append(consumptionBinding)
        result.artifacts.append(attestationBinding)
        return result
    }
}
