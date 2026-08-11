import CircuiteFoundation
import DesignFlowKernel
import Foundation
import ToolQualification

public struct XcircuiteOperationReadinessEvidenceVerifier:
    XcircuiteOperationReadinessEvidenceVerifying
{
    private let artifactVerifier: XcircuiteArtifactBindingVerifier

    public init(reader: any XcircuiteArtifactBindingReading) {
        artifactVerifier = XcircuiteArtifactBindingVerifier(reader: reader)
    }

    public func verifyBehavioralEvidence(
        _ evidenceArtifact: FlowArtifactBinding,
        for registration: XcircuiteOperationRegistration,
        maximumArtifactByteCount: UInt64
    ) async throws -> XcircuiteVerifiedOperationBehavioralEvidence {
        let data = try await verifiedContent(
            for: evidenceArtifact,
            maximumArtifactByteCount: maximumArtifactByteCount
        )
        let evidence: XcircuiteOperationBehavioralEvidence
        do {
            evidence = try JSONDecoder().decode(
                XcircuiteOperationBehavioralEvidence.self,
                from: data
            )
        } catch {
            throw XcircuiteOperationReadinessEvidenceVerificationError
                .artifactDecodeFailed(
                    logicalID: evidenceArtifact.logicalID,
                    reason: String(describing: error)
                )
        }
        guard evidence.operationKey == registration.key,
              evidence.handlerVersion == registration.handlerVersion,
              evidence.handlerIdentity == registration.handlerIdentity,
              !evidence.suiteID.isEmpty,
              !evidence.executionID.isEmpty else {
            throw XcircuiteOperationReadinessEvidenceVerificationError
                .behavioralEvidenceRegistrationMismatch(registration.key)
        }
        guard evidence.outcome == .passed else {
            throw XcircuiteOperationReadinessEvidenceVerificationError
                .behavioralExecutionFailed(registration.key)
        }
        guard !evidence.executionEvidence.isEmpty else {
            throw XcircuiteOperationReadinessEvidenceVerificationError
                .missingBehavioralExecutionEvidence(registration.key)
        }
        var artifactIDs = Set<ArtifactID>()
        for binding in evidence.executionEvidence {
            guard artifactIDs.insert(binding.reference.id).inserted else {
                throw XcircuiteOperationReadinessEvidenceVerificationError
                    .duplicateBehavioralExecutionEvidence(binding.reference.id)
            }
            _ = try await verifiedContent(
                for: binding,
                maximumArtifactByteCount: maximumArtifactByteCount
            )
        }
        return XcircuiteVerifiedOperationBehavioralEvidence(
            evidence: evidence,
            evidenceArtifact: evidenceArtifact,
            verifiedArtifactBindings: [evidenceArtifact] + evidence.executionEvidence
        )
    }

    public func verifyProductionQualification(
        recordArtifact: FlowArtifactBinding,
        supportingArtifacts: [FlowArtifactBinding],
        expectedToolID: String,
        for registration: XcircuiteOperationRegistration,
        behavioralEvidence: XcircuiteVerifiedOperationBehavioralEvidence,
        evaluatedAt: Date,
        maximumArtifactByteCount: UInt64
    ) async throws -> XcircuiteVerifiedOperationProductionQualification {
        guard behavioralEvidence.operationKey == registration.key,
              behavioralEvidence.handlerVersion == registration.handlerVersion,
              behavioralEvidence.handlerIdentity == registration.handlerIdentity else {
            throw XcircuiteOperationReadinessEvidenceVerificationError
                .qualificationRegistrationMismatch(registration.key)
        }
        var bindingsByReference: [ArtifactReference: FlowArtifactBinding] = [:]
        for binding in [recordArtifact] + supportingArtifacts {
            if let existing = bindingsByReference[binding.reference],
               existing != binding {
                throw XcircuiteOperationReadinessEvidenceVerificationError
                    .duplicateQualificationArtifact(binding.reference.id)
            }
            bindingsByReference[binding.reference] = binding
        }
        let reader = QualificationArtifactReader(
            bindingsByReference: bindingsByReference,
            verifier: artifactVerifier,
            maximumArtifactByteCount: maximumArtifactByteCount
        )
        let record: ToolQualificationRecord
        do {
            record = try await ToolQualificationRecordValidator().validatedRecord(
                referencedBy: recordArtifact.reference,
                expectedToolID: expectedToolID,
                reading: reader
            )
        } catch let error as QualificationArtifactReaderError {
            switch error {
            case .missing(let artifactID):
                throw XcircuiteOperationReadinessEvidenceVerificationError
                    .qualificationArtifactSetMissing(artifactID)
            case .verificationFailed(let logicalID, let reason):
                throw XcircuiteOperationReadinessEvidenceVerificationError
                    .artifactVerificationFailed(
                        logicalID: logicalID,
                        reason: reason
                    )
            }
        } catch {
            throw XcircuiteOperationReadinessEvidenceVerificationError
                .qualificationValidationFailed(String(describing: error))
        }
        guard record.descriptor.capabilities.contains(where: {
            $0.operationID == registration.key.operationID
        }) else {
            throw XcircuiteOperationReadinessEvidenceVerificationError
                .qualificationOperationMissing(registration.key.operationID)
        }
        guard record.descriptor.trustProfile.level == .productionEligible,
              record.descriptor.trustProfile.processQualification?.isQualified(
                at: evaluatedAt
              ) == true else {
            throw XcircuiteOperationReadinessEvidenceVerificationError
                .qualificationNotProductionEligible(expectedToolID)
        }
        return XcircuiteVerifiedOperationProductionQualification(
            operationKey: registration.key,
            handlerVersion: registration.handlerVersion,
            handlerIdentity: registration.handlerIdentity,
            record: record,
            recordArtifact: recordArtifact,
            verifiedArtifactBindings: Array(bindingsByReference.values).sorted {
                $0.logicalID < $1.logicalID
            }
        )
    }

    private func verifiedContent(
        for binding: FlowArtifactBinding,
        maximumArtifactByteCount: UInt64
    ) async throws -> Data {
        do {
            return try await artifactVerifier.loadVerifiedContent(
                for: binding,
                maximumArtifactByteCount: maximumArtifactByteCount
            )
        } catch let error {
            throw XcircuiteOperationReadinessEvidenceVerificationError
                .artifactVerificationFailed(
                    logicalID: binding.logicalID,
                    reason: error
                )
        }
    }
}

private struct QualificationArtifactReader: ToolQualificationArtifactReading {
    let bindingsByReference: [ArtifactReference: FlowArtifactBinding]
    let verifier: XcircuiteArtifactBindingVerifier
    let maximumArtifactByteCount: UInt64

    func verifiedData(for reference: ArtifactReference) async throws -> Data {
        guard let binding = bindingsByReference[reference] else {
            throw QualificationArtifactReaderError.missing(reference.id)
        }
        do {
            return try await verifier.loadVerifiedContent(
                for: binding,
                maximumArtifactByteCount: maximumArtifactByteCount
            )
        } catch let error {
            throw QualificationArtifactReaderError.verificationFailed(
                logicalID: binding.logicalID,
                reason: error
            )
        }
    }
}

private enum QualificationArtifactReaderError: Error {
    case missing(ArtifactID)
    case verificationFailed(
        logicalID: String,
        reason: XcircuiteArtifactBindingVerificationError
    )
}
