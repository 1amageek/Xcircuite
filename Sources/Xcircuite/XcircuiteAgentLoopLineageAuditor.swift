import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import ReleaseCore
import ToolQualification

public struct XcircuiteAgentLoopLineageAuditor: Sendable {
    private let operationRegistry: XcircuiteOperationRegistry
    private let reader: any XcircuiteAgentLoopLineageArtifactReading
    private let artifactVerifier: XcircuiteArtifactBindingVerifier
    private let maximumArtifactByteCount: UInt64

    public init(
        operationRegistry: XcircuiteOperationRegistry,
        reader: any XcircuiteAgentLoopLineageArtifactReading,
        maximumArtifactByteCount: UInt64 = 64 * 1_024 * 1_024,
        digester: any ContentDigesting = SHA256ContentDigester()
    ) {
        self.operationRegistry = operationRegistry
        self.reader = reader
        self.artifactVerifier = XcircuiteArtifactBindingVerifier(
            reader: reader,
            digester: digester
        )
        self.maximumArtifactByteCount = maximumArtifactByteCount
    }

    public func audit(
        lineageArtifact: FlowArtifactBinding
    ) async throws -> XcircuiteAgentLoopLineageVerification {
        let lineageData = try await content(
            for: lineageArtifact,
            role: "lineage"
        )
        let lineage: XcircuiteAgentLoopLineage
        do {
            lineage = try JSONDecoder().decode(
                XcircuiteAgentLoopLineage.self,
                from: lineageData
            )
        } catch {
            throw XcircuiteAgentLoopLineageValidationError
                .artifactPayloadMismatch(role: "lineage")
        }
        try XcircuiteAgentLoopLineageValidator(
            operationRegistry: operationRegistry
        ).validate(lineage)

        _ = try await content(for: lineage.artifacts.source, role: "source")
        try await requirePayload(
            lineage.dependencyGraph,
            from: lineage.artifacts.dependencyGraph,
            role: "dependencyGraph"
        )
        try await requirePayload(
            lineage.dependencyResolutionEvidence,
            from: lineage.artifacts.dependencyResolutionEvidence,
            role: "dependencyResolutionEvidence"
        )
        try await requirePayload(
            lineage.planningProblem,
            from: lineage.artifacts.planningProblem,
            role: "planningProblem"
        )
        try await requirePayload(
            lineage.candidatePlan,
            from: lineage.artifacts.candidatePlan,
            role: "candidatePlan"
        )
        try await requirePayload(
            lineage.mutationPlan,
            from: lineage.artifacts.mutationPlan,
            role: "mutationPlan"
        )
        try await requirePayload(
            lineage.commitExecution,
            from: lineage.artifacts.commitExecution,
            role: "commitExecution"
        )
        try await requirePayload(
            lineage.revisionDiff,
            from: lineage.artifacts.revisionDiff,
            role: "revisionDiff"
        )
        if let importStageResult = lineage.importStageResult,
           let importStageEvidenceArtifact = lineage.artifacts
            .importStageEvidence,
           let importStageResultArtifact = lineage.artifacts.importStageResult {
            try await requirePayload(
                importStageResult,
                from: importStageEvidenceArtifact,
                role: "importStageEvidence"
            )
            try await requirePayload(
                importStageResult.result,
                from: importStageResultArtifact,
                role: "importStageResult"
            )
            try await validateImportSourceRun(
                importStageResult,
                lineage: lineage
            )
        }
        for (index, importArtifact) in lineage.artifacts
            .importStageArtifacts.enumerated() {
            _ = try await content(
                for: importArtifact,
                role: "importStageArtifacts[\(index)]"
            )
        }
        try await requirePayload(
            lineage.verificationEvidence,
            from: lineage.artifacts.verificationEvidence,
            role: "verificationEvidence"
        )
        try await requirePayload(
            lineage.promotionDecision,
            from: lineage.artifacts.promotionDecision,
            role: "promotionDecision"
        )
        try await requirePayload(
            lineage.promotionAuthorization,
            from: lineage.artifacts.promotionAuthorization,
            role: "promotionAuthorization"
        )
        for (index, approval) in lineage.artifacts.approvalArtifacts.enumerated() {
            let approvalData = try await content(
                for: approval,
                role: "approvalArtifacts[\(index)]"
            )
            let approvalRecord: FlowApprovalRecord
            do {
                approvalRecord = try JSONDecoder().decode(
                    FlowApprovalRecord.self,
                    from: approvalData
                )
            } catch {
                throw XcircuiteAgentLoopLineageValidationError
                    .approvalArtifactInvalid(
                        logicalID: approval.logicalID,
                        reason: "The artifact is not a FlowApprovalRecord."
                    )
            }
            try validateApproval(
                approvalRecord,
                binding: approval,
                lineage: lineage
            )
        }
        for (index, approval) in lineage.artifacts.releaseApprovalArtifacts.enumerated() {
            let approvalData = try await content(
                for: approval,
                role: "releaseApprovalArtifacts[\(index)]"
            )
            let approvalRecord: FlowApprovalRecord
            do {
                approvalRecord = try JSONDecoder().decode(
                    FlowApprovalRecord.self,
                    from: approvalData
                )
            } catch {
                throw XcircuiteAgentLoopLineageValidationError
                    .approvalArtifactInvalid(
                        logicalID: approval.logicalID,
                        reason: "The artifact is not a FlowApprovalRecord."
                    )
            }
            _ = try await content(
                for: approvalRecord.evidence.stageResult,
                role: "releaseApprovalArtifacts[\(index)].stageResult"
            )
            try await validateReleaseApproval(
                approvalRecord,
                binding: approval,
                lineage: lineage
            )
        }
        for (index, verification) in lineage.artifacts.verificationArtifacts.enumerated() {
            _ = try await content(
                for: verification,
                role: "verificationArtifacts[\(index)]"
            )
        }
        let qualificationState = try await verifyQualifications(in: lineage)
        try await requirePayload(
            lineage.promotionRecord,
            from: lineage.artifacts.promotionRecord,
            role: "promotionRecord"
        )
        try await requirePayload(
            lineage.releaseBundle,
            from: lineage.artifacts.releaseBundle,
            role: "releaseBundle"
        )

        return XcircuiteAgentLoopLineageVerification(
            lineage: lineage,
            lineageArtifact: lineageArtifact,
            verifiedArtifactIdentities: Set(
                ([lineageArtifact] + lineage.artifacts.all).map(\.reference.id)
            ),
            qualificationState: qualificationState
        )
    }

    private func requirePayload<Value: Decodable & Equatable & Sendable>(
        _ expected: Value,
        from binding: FlowArtifactBinding,
        role: String
    ) async throws {
        let data = try await content(for: binding, role: role)
        let decoded: Value
        do {
            decoded = try JSONDecoder().decode(Value.self, from: data)
        } catch {
            throw XcircuiteAgentLoopLineageValidationError
                .artifactPayloadMismatch(role: role)
        }
        guard decoded == expected else {
            throw XcircuiteAgentLoopLineageValidationError
                .artifactPayloadMismatch(role: role)
        }
    }

    private func validateApproval(
        _ approval: FlowApprovalRecord,
        binding: FlowArtifactBinding,
        lineage: XcircuiteAgentLoopLineage
    ) throws {
        guard approval.runID == lineage.runID else {
            throw XcircuiteAgentLoopLineageValidationError
                .approvalArtifactInvalid(
                    logicalID: binding.logicalID,
                    reason: "The approval run does not match the lineage run."
                )
        }
        guard !approval.stageID.isEmpty else {
            throw XcircuiteAgentLoopLineageValidationError
                .approvalArtifactInvalid(
                    logicalID: binding.logicalID,
                    reason: "The approval stage identity is empty."
                )
        }
        guard approval.reviewerKind == .human else {
            throw XcircuiteAgentLoopLineageValidationError
                .approvalArtifactInvalid(
                    logicalID: binding.logicalID,
                    reason: "Candidate promotion requires a human reviewer."
                )
        }
        guard approval.verdict == .approved || approval.verdict == .waived else {
            throw XcircuiteAgentLoopLineageValidationError
                .approvalArtifactInvalid(
                    logicalID: binding.logicalID,
                    reason: "A rejected approval cannot authorize promotion."
                )
        }
        guard approval.evidence.plan.reference
                == lineage.verificationEvidence.commitReceipt,
              approval.evidence.stageResult
                == lineage.artifacts.verificationEvidence,
              approval.evidence.designDiff
                == lineage.artifacts.revisionDiff else {
            throw XcircuiteAgentLoopLineageValidationError
                .approvalArtifactInvalid(
                    logicalID: binding.logicalID,
                    reason: "The approval does not bind the exact candidate evidence."
                )
        }
        guard approval.createdAt <= lineage.promotionDecision.decidedAt else {
            throw XcircuiteAgentLoopLineageValidationError
                .approvalArtifactInvalid(
                    logicalID: binding.logicalID,
                    reason: "The approval was created after the promotion decision."
                )
        }
    }

    private func validateReleaseApproval(
        _ approval: FlowApprovalRecord,
        binding: FlowArtifactBinding,
        lineage: XcircuiteAgentLoopLineage
    ) async throws {
        guard approval.runID == lineage.runID,
              !approval.stageID.isEmpty,
              approval.reviewerKind == .human,
              approval.verdict == .approved || approval.verdict == .waived else {
            throw XcircuiteAgentLoopLineageValidationError
                .approvalArtifactInvalid(
                    logicalID: binding.logicalID,
                    reason: "Release requires an accepted human approval for the same run."
                )
        }
        let reviewedArtifact = approval.evidence.stageResult
        guard approval.evidence.plan.reference
                == lineage.verificationEvidence.commitReceipt,
              approval.evidence.designDiff == lineage.artifacts.revisionDiff,
              reviewedArtifact.role == .output,
              reviewedArtifact.format == .json,
              lineage.releaseBundle.contentIdentities.contains(
                reviewedArtifact.reference.id
              ),
              lineage.releaseBundle.approvalContentIdentities.contains(
                binding.reference.id
              ) else {
            throw XcircuiteAgentLoopLineageValidationError
                .approvalArtifactInvalid(
                    logicalID: binding.logicalID,
                    reason: "The release approval does not bind the exact signoff bundle and candidate diff."
                )
        }
        let reviewedData = try await content(for: reviewedArtifact, role: "releaseReviewedSnapshot")
        let reviewed = try JSONDecoder().decode(FlowStageResult.self, from: reviewedData)
        guard reviewed.stageID == approval.stageID,
              reviewed.artifacts.contains(where: { artifact in
                  artifact.role == .output && artifact.kind == .release && artifact.format == .json
                    && lineage.releaseBundle.contentIdentities.contains(artifact.reference.id)
              }) else {
            throw XcircuiteAgentLoopLineageValidationError.approvalArtifactInvalid(
                logicalID: binding.logicalID, reason: "The reviewed stage snapshot does not retain its exact signoff bundle.")
        }
        guard approval.createdAt >= lineage.promotionRecord.recordedAt else {
            throw XcircuiteAgentLoopLineageValidationError
                .approvalArtifactInvalid(
                    logicalID: binding.logicalID,
                    reason: "The release approval predates candidate promotion."
                )
        }
    }

    private func validateImportSourceRun(
        _ retained: XcircuiteRetainedImportStageResult,
        lineage: XcircuiteAgentLoopLineage
    ) async throws {
        let manifest: FlowRunManifest
        do {
            manifest = try await reader.loadRunManifest(
                runID: retained.sourceRunID
            )
        } catch {
            throw XcircuiteAgentLoopLineageValidationError
                .artifactReadFailed(
                    role: "importSourceRun",
                    reason: String(describing: error)
                )
        }
        guard manifest.runID == retained.sourceRunID,
              manifest.status.isTerminal,
              manifest.artifacts.contains(retained.artifact),
              retained.result.artifacts.allSatisfy(
                manifest.artifacts.contains
              ),
              retained.artifact == lineage.artifacts.importStageResult,
              retained.result.artifacts
                == lineage.artifacts.importStageArtifacts else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "importSourceRun"
            )
        }
    }

    private func verifyQualifications(
        in lineage: XcircuiteAgentLoopLineage
    ) async throws -> XcircuiteAgentLoopLineageQualificationState {
        guard !lineage.artifacts.qualificationRecords.isEmpty else {
            throw XcircuiteAgentLoopLineageValidationError
                .qualificationArtifactInvalid(
                    logicalID: "qualificationRecords",
                    reason: "At least one ToolQualificationRecord is required."
                )
        }
        let allBindings = lineage.artifacts.qualificationRecords
            + lineage.artifacts.qualificationEvidenceArtifacts
        var bindingsByReference: [ArtifactReference: FlowArtifactBinding] = [:]
        for (index, binding) in allBindings.enumerated() {
            _ = try await content(
                for: binding,
                role: "qualificationArtifacts[\(index)]"
            )
            if let existing = bindingsByReference[binding.reference],
               existing != binding {
                throw XcircuiteAgentLoopLineageValidationError
                    .qualificationArtifactInvalid(
                        logicalID: binding.logicalID,
                        reason: "Qualification artifact identity has conflicting bindings."
                    )
            }
            bindingsByReference[binding.reference] = binding
        }
        let qualificationReader = LineageQualificationArtifactReader(
            bindingsByReference: bindingsByReference,
            verifier: artifactVerifier,
            maximumArtifactByteCount: maximumArtifactByteCount
        )
        var records: [ToolQualificationRecord] = []
        for binding in lineage.artifacts.qualificationRecords {
            let data = try await content(
                for: binding,
                role: "qualificationRecord"
            )
            let decoded: ToolQualificationRecord
            do {
                decoded = try ToolQualificationRecord.decodeCanonical(from: data)
            } catch {
                throw XcircuiteAgentLoopLineageValidationError
                    .qualificationArtifactInvalid(
                        logicalID: binding.logicalID,
                        reason: "The artifact is not a canonical ToolQualificationRecord."
                    )
            }
            let validated: ToolQualificationRecord
            do {
                validated = try await ToolQualificationRecordValidator()
                    .validatedRecord(
                        referencedBy: binding.reference,
                        expectedToolID: decoded.descriptor.toolID,
                        reading: qualificationReader
                    )
            } catch {
                throw XcircuiteAgentLoopLineageValidationError
                    .qualificationArtifactInvalid(
                        logicalID: binding.logicalID,
                        reason: String(describing: error)
                    )
            }
            guard validated.descriptor.trustProfile.level > .unknown else {
                throw XcircuiteAgentLoopLineageValidationError
                    .qualificationArtifactInvalid(
                        logicalID: binding.logicalID,
                        reason: "Unknown tool trust cannot qualify retained verification."
                    )
            }
            records.append(validated)
        }

        var requiredStageIDs = Set(
            lineage.candidatePlan.verificationRequirements.compactMap { requirement in
                requirement.kind == .flowStage ? requirement.stageID : nil
            }
        )
        if let importStageResult = lineage.importStageResult {
            requiredStageIDs.insert(importStageResult.result.stageID)
        }
        for stageID in requiredStageIDs where !records.contains(where: { record in
            record.descriptor.capabilities.contains { $0.operationID == stageID }
        }) {
            throw XcircuiteAgentLoopLineageValidationError
                .qualificationArtifactInvalid(
                    logicalID: "qualificationRecords",
                    reason: "No qualification record covers verification stage \(stageID)."
                )
        }
        let productionQualified = !requiredStageIDs.isEmpty
            && requiredStageIDs.allSatisfy { stageID in
                records.contains { record in
                    record.descriptor.capabilities.contains {
                        $0.operationID == stageID
                    }
                        && record.descriptor.trustProfile.level == .productionEligible
                        && record.descriptor.trustProfile.processQualification?.isQualified(
                            at: lineage.promotionDecision.decidedAt
                        ) == true
                }
            }
        return productionQualified ? .productionQualified : .behaviorallyVerified
    }

    private func content(
        for binding: FlowArtifactBinding,
        role: String
    ) async throws -> Data {
        do {
            return try await artifactVerifier.loadVerifiedContent(
                for: binding,
                maximumArtifactByteCount: maximumArtifactByteCount
            )
        } catch {
            throw XcircuiteAgentLoopLineageValidationError.artifactReadFailed(
                role: role,
                reason: String(describing: error)
            )
        }
    }
}

private struct LineageQualificationArtifactReader:
    ToolQualificationArtifactReading
{
    let bindingsByReference: [ArtifactReference: FlowArtifactBinding]
    let verifier: XcircuiteArtifactBindingVerifier
    let maximumArtifactByteCount: UInt64

    func verifiedData(for reference: ArtifactReference) async throws -> Data {
        guard let binding = bindingsByReference[reference] else {
            throw LineageQualificationArtifactReaderError
                .missingArtifact(reference.id)
        }
        return try await verifier.loadVerifiedContent(
            for: binding,
            maximumArtifactByteCount: maximumArtifactByteCount
        )
    }
}

private enum LineageQualificationArtifactReaderError: Error {
    case missingArtifact(ArtifactID)
}
