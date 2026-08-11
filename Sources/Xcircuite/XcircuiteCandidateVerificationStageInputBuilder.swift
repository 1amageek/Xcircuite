import CircuiteFoundation
import DesignFlowKernel
import Foundation

public struct XcircuiteCandidateVerificationStageInputBuilder:
    XcircuiteCandidateVerificationStageInputBuilding {
    private let persistence: any XcircuiteCandidateVerificationContextArtifactPersisting
    private let producer: ProducerIdentity?

    public init(
        persistence: any XcircuiteCandidateVerificationContextArtifactPersisting,
        producer: ProducerIdentity? = nil
    ) {
        self.persistence = persistence
        self.producer = producer
    }

    public func build(
        commitExecution: XcircuiteCandidateCommitExecution,
        commitExecutionArtifact: FlowArtifactBinding,
        requirement: XcircuiteVerificationRequirement,
        inputs: [XcircuiteCandidateVerificationInput],
        maximumArtifactByteCount: UInt64
    ) async throws -> XcircuiteCandidateVerificationStageInput {
        guard case .committed(let receipt) = commitExecution.commitResult else {
            throw XcircuiteCandidateVerificationStageInputBuilderError
                .candidateNotCommitted
        }
        guard requirement.kind == .flowStage else {
            throw XcircuiteCandidateVerificationStageInputBuilderError
                .requirementIsNotFlowStage(requirement.requirementID)
        }
        guard let stageID = requirement.stageID, !stageID.isEmpty else {
            throw XcircuiteCandidateVerificationStageInputBuilderError
                .requirementMissingStageID(requirement.requirementID)
        }
        guard let canonicalResultLogicalID = requirement.canonicalResultLogicalID,
              !canonicalResultLogicalID.isEmpty else {
            throw XcircuiteCandidateVerificationStageInputBuilderError
                .requirementMissingCanonicalResultLogicalID(requirement.requirementID)
        }
        guard let attestationLogicalID = requirement.attestationLogicalID,
              !attestationLogicalID.isEmpty else {
            throw XcircuiteCandidateVerificationStageInputBuilderError
                .requirementMissingAttestationLogicalID(requirement.requirementID)
        }
        let context = XcircuiteCandidateVerificationContext(
            runID: commitExecution.runID,
            stageID: stageID,
            evidenceType: requirement.requiredEvidenceType,
            candidateRevision: receipt.candidateRevision,
            semanticGraphDigest: commitExecution.editScope.semanticGraphDigest,
            commitReceipt: commitExecutionArtifact.reference,
            inputDeclarations: inputs.map(\.declaration),
            canonicalResultLogicalID: canonicalResultLogicalID,
            attestationLogicalID: attestationLogicalID,
            maximumArtifactByteCount: maximumArtifactByteCount
        )
        do {
            try XcircuiteCandidateVerificationContextValidator().validate(context)
        } catch let error {
            throw XcircuiteCandidateVerificationStageInputBuilderError
                .contextInvalid(error)
        }
        let data: Data
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            data = try encoder.encode(context)
        } catch {
            throw XcircuiteCandidateVerificationStageInputBuilderError
                .encodingFailed(String(describing: error))
        }
        let contextArtifact: FlowArtifactBinding
        do {
            contextArtifact = try await persistence.persistProjectArtifact(
                content: data,
                logicalID: try XcircuiteCandidateVerificationContext.logicalID(
                    for: stageID
                ),
                relativePath: try ArtifactRelativePath(segments: [
                    ".xcircuite", "candidate-verification-contexts",
                    commitExecution.runID, stageID, "context.json",
                ]),
                descriptor: ArtifactDescriptor(
                    role: .input,
                    kind: .evidence,
                    format: .json
                ),
                producer: producer,
                mode: .immutable
            )
        } catch {
            throw XcircuiteCandidateVerificationStageInputBuilderError
                .persistenceFailed(String(describing: error))
        }
        return XcircuiteCandidateVerificationStageInput(
            stageID: stageID,
            context: context,
            contextArtifact: contextArtifact,
            inputs: inputs
        )
    }
}
