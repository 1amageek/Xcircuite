import CircuiteFoundation
import DesignFlowKernel
import Foundation

public struct XcircuiteCandidateAttestationStageEvidenceExtractor:
    XcircuiteCandidateStageEvidenceExtracting {
    public let stageID: String
    public let evidenceType: String
    public let canonicalResultLogicalID: String
    public let attestationLogicalID: String

    public init(
        stageID: String,
        evidenceType: String,
        canonicalResultLogicalID: String,
        attestationLogicalID: String
    ) {
        self.stageID = stageID
        self.evidenceType = evidenceType
        self.canonicalResultLogicalID = canonicalResultLogicalID
        self.attestationLogicalID = attestationLogicalID
    }

    public func extractEvidence(
        from stageResult: FlowStageResult,
        runID: String,
        candidateRevision: DesignRevisionReference,
        semanticGraphDigest: ContentDigest,
        commitReceipt: ArtifactReference,
        expectedInputArtifacts: [ArtifactReference],
        reading reader: any XcircuiteArtifactBindingReading,
        maximumArtifactByteCount: UInt64
    ) async throws(XcircuiteCandidateStageEvidenceExtractionError)
        -> FlowCandidateStageEvidence {
        guard stageResult.stageID == stageID else {
            throw XcircuiteCandidateStageEvidenceExtractionError.stageIDMismatch(
                expected: stageID,
                actual: stageResult.stageID
            )
        }
        let bindings = stageResult.artifacts.filter {
            $0.logicalID == attestationLogicalID
        }
        guard bindings.count == 1, let binding = bindings.first else {
            throw XcircuiteCandidateStageEvidenceExtractionError
                .attestationArtifactCount(bindings.count)
        }
        let data: Data
        do {
            data = try await XcircuiteArtifactBindingVerifier(
                reader: reader
            ).loadVerifiedContent(
                for: binding,
                maximumArtifactByteCount: maximumArtifactByteCount
            )
        } catch let error {
            throw XcircuiteCandidateStageEvidenceExtractionError
                .artifactVerificationFailed(error)
        }
        let attestation: FlowCandidateStageAttestation
        do {
            attestation = try JSONDecoder().decode(
                FlowCandidateStageAttestation.self,
                from: data
            )
            try FlowCandidateStageAttestationValidator().validate(attestation)
        } catch {
            throw XcircuiteCandidateStageEvidenceExtractionError
                .invalidAttestation(String(describing: error))
        }

        guard attestation.runID == runID else {
            throw XcircuiteCandidateStageEvidenceExtractionError.runIDMismatch
        }
        guard attestation.stageID == stageID else {
            throw XcircuiteCandidateStageEvidenceExtractionError.stageIDMismatch(
                expected: stageID,
                actual: attestation.stageID
            )
        }
        guard attestation.evidenceType == evidenceType else {
            throw XcircuiteCandidateStageEvidenceExtractionError.evidenceTypeMismatch
        }
        guard attestation.candidateRevision == candidateRevision else {
            throw XcircuiteCandidateStageEvidenceExtractionError.candidateRevisionMismatch
        }
        guard attestation.semanticGraphDigest == semanticGraphDigest else {
            throw XcircuiteCandidateStageEvidenceExtractionError.semanticGraphDigestMismatch
        }
        guard attestation.commitReceipt == commitReceipt else {
            throw XcircuiteCandidateStageEvidenceExtractionError.commitReceiptMismatch
        }
        guard attestation.status == stageResult.status else {
            throw XcircuiteCandidateStageEvidenceExtractionError.stageStatusMismatch
        }
        let canonicalResults = stageResult.artifacts.filter {
            $0.logicalID == canonicalResultLogicalID
        }
        guard canonicalResults.count == 1,
              canonicalResults.first?.reference == attestation.result else {
            throw XcircuiteCandidateStageEvidenceExtractionError
                .canonicalResultMismatch
        }
        guard attestation.inputArtifacts == expectedInputArtifacts else {
            throw XcircuiteCandidateStageEvidenceExtractionError.inputArtifactsMismatch
        }

        let outputBindings = stageResult.artifacts.filter { $0.role == .output }
        let outputReferences = outputBindings.map(\.reference)
        let duplicateLogicalIDs = Dictionary(
            grouping: outputBindings,
            by: \.reference
        ).values
            .filter { $0.count > 1 }
            .flatMap { $0.map(\.logicalID) }
            .sorted()
        guard duplicateLogicalIDs.isEmpty else {
            throw XcircuiteCandidateStageEvidenceExtractionError
                .duplicateOutputArtifacts(duplicateLogicalIDs)
        }
        let attestedOutputs = [attestation.result]
            + attestation.rawEvidence
            + [binding.reference]
        guard Set(outputReferences) == Set(attestedOutputs),
              outputReferences.count == attestedOutputs.count else {
            throw XcircuiteCandidateStageEvidenceExtractionError
                .outputArtifactsMismatch
        }

        return FlowCandidateStageEvidence(
            stageID: stageID,
            candidateRevision: candidateRevision,
            semanticGraphDigest: semanticGraphDigest,
            result: attestation.result,
            rawEvidence: attestation.rawEvidence + [binding.reference],
            status: stageResult.status
        )
    }
}

public enum XcircuiteCandidateStageEvidenceExtractionError:
    Error, Sendable, Hashable {
    case stageIDMismatch(expected: String, actual: String)
    case attestationArtifactCount(Int)
    case artifactVerificationFailed(XcircuiteArtifactBindingVerificationError)
    case invalidAttestation(String)
    case runIDMismatch
    case evidenceTypeMismatch
    case candidateRevisionMismatch
    case semanticGraphDigestMismatch
    case commitReceiptMismatch
    case stageStatusMismatch
    case canonicalResultMismatch
    case inputArtifactsMismatch
    case duplicateOutputArtifacts([String])
    case outputArtifactsMismatch
}
