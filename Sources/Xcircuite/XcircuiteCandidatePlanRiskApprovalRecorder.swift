import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation

public struct XcircuiteCandidatePlanRiskApprovalRecorder: Sendable {
    private let workspaceStore: XcircuiteWorkspaceStore

    public init(workspaceStore: XcircuiteWorkspaceStore) {
        self.workspaceStore = workspaceStore
    }

    public func recordApproval(
        request: XcircuiteCandidatePlanRiskApprovalRequest,
        projectRoot: URL
    ) async throws -> XcircuiteCandidatePlanRiskApprovalResult {
        _ = projectRoot
        let validator = FlowIdentifierValidator()
        try validator.validate(request.runID, kind: .runID)
        try validator.validate(request.approvalID, kind: .stageID)

        let ledger = try await workspaceStore.loadAttestedRunLedger(runID: request.runID)
        let (verificationBinding, planVerification) = try await currentVerification(in: ledger)
        let reviewedPlanReference = planVerification.candidatePlanRef
        let reviewedPlanBinding = try exactBinding(
            for: reviewedPlanReference,
            in: ledger.artifacts
        )
        let reviewedPlan: XcircuitePlanningCandidateDraft = try await decodedArtifact(
            reviewedPlanBinding,
            as: XcircuitePlanningCandidateDraft.self
        )
        guard reviewedPlan.runID == request.runID,
              reviewedPlan.planID == planVerification.planID,
              reviewedPlan.problemID == planVerification.problemID,
              planVerification.artifactRefs.contains(reviewedPlanReference) else {
            throw XcircuiteCandidatePlanVerificationError.stalePlanVerification(
                "The retained verification does not bind its reviewed candidate plan."
            )
        }
        try validateEvidence(
            plan: reviewedPlan,
            planReference: reviewedPlanReference,
            verification: planVerification,
            request: request
        )
        let approval = FlowApprovalRecord(
            runID: request.runID,
            stageID: request.approvalID,
            verdict: request.verdict,
            reviewer: request.reviewer,
            reviewerKind: request.reviewerKind,
            note: request.note,
            createdAt: request.decidedAt,
            evidence: FlowApprovalEvidenceBinding(
                plan: reviewedPlanBinding,
                stageResult: verificationBinding
            )
        )
        let approvalPath = "\(XcircuiteWorkspaceLayout.directoryName)/runs/\(request.runID)/approvals/\(request.approvalID).json"
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let approvalContent = try encoder.encode(approval)
        let approvalRelativePath = try ArtifactRelativePath(
            segments: approvalPath.split(separator: "/").map(String.init)
        )
        let approvalReference = try ArtifactReference(
            digest: SHA256ContentDigester().digest(data: approvalContent, using: .sha256),
            byteCount: UInt64(approvalContent.count),
            descriptor: ArtifactDescriptor(role: .output, kind: .report, format: .json)
        )
        let approvalArtifact = try FlowArtifactBinding(
            logicalID: "approval-\(request.approvalID)",
            reference: approvalReference,
            availability: .local(
                artifactID: approvalReference.id,
                rootID: XcircuiteWorkspaceStore.workspaceArtifactRootID,
                relativePath: approvalRelativePath
            )
        )
        let action = FlowRunActionRecord(
            actionID: "\(request.runID)-\(request.approvalID)-approval",
            runID: request.runID,
            stageID: request.approvalID,
            actor: FlowRunActor(kind: request.reviewerKind, identifier: request.reviewer),
            actionKind: "planning.approve-candidate-plan-risk",
            status: request.verdict == .approved ? .succeeded : .failed,
            inputs: [reviewedPlanReference, verificationBinding.reference],
            outputs: [approvalArtifact.reference],
            diagnostics: [
                FlowRunDiagnostic(
                    severity: request.verdict == .approved ? .info : .warning,
                    code: request.verdict == .approved ? "risk-approval-recorded" : "risk-approval-rejected",
                    message: "Recorded \(request.verdict.rawValue) decision for planning risk approval \(request.approvalID)."
                ),
            ],
            createdAt: request.decidedAt
        )
        _ = try await workspaceStore.appendApprovalArtifact(
            content: approvalContent,
            logicalID: approvalArtifact.logicalID,
            relativePath: approvalRelativePath,
            descriptor: approvalArtifact.descriptor,
            producer: approvalArtifact.producer,
            approval: approval,
            action: action
        )

        return XcircuiteCandidatePlanRiskApprovalResult(
            status: request.verdict.rawValue,
            runID: request.runID,
            approvalID: request.approvalID,
            approvalPath: approvalPath,
            approval: approval,
            approvalArtifact: approvalArtifact,
            nextActions: ["verify-candidate-plan", "execute-candidate-plan"]
        )
    }

    private func currentVerification(
        in ledger: FlowRunLedger
    ) async throws -> (FlowArtifactBinding, XcircuitePlanVerification) {
        let retainedReferences = Set(ledger.actions.flatMap(\.outputs))
        for action in ledger.actions.reversed() where
            action.actionKind == "planning.verify-candidate-plan" {
            for binding in ledger.artifacts where
                binding.logicalID == XcircuitePlanningArtifactStore.planVerificationArtifactID
                    && action.outputs.contains(binding.reference)
                    && retainedReferences.contains(binding.reference) {
                let verification: XcircuitePlanVerification = try await decodedArtifact(
                    binding,
                    as: XcircuitePlanVerification.self
                )
                guard verification.runID == ledger.runID,
                      action.runID == ledger.runID,
                      action.inputs == [verification.candidatePlanRef] else {
                    continue
                }
                return (binding, verification)
            }
        }
        throw XcircuiteRuntimeError.invalidConfiguration(
            "Approval evidence requires an action-bound plan verification."
        )
    }

    private func decodedArtifact<Value: Decodable>(
        _ binding: FlowArtifactBinding,
        as type: Value.Type
    ) async throws -> Value {
        let data = try await workspaceStore.loadArtifactContent(for: binding)
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw XcircuiteCandidatePlanVerificationError.invalidArtifactPayload(
                path: binding.path,
                reason: error.localizedDescription
            )
        }
    }

    private func exactBinding(
        for reference: ArtifactReference,
        in bindings: [FlowArtifactBinding]
    ) throws -> FlowArtifactBinding {
        let matches = bindings.filter { $0.reference == reference }
        guard matches.count == 1, let binding = matches.first else {
            throw XcircuiteCandidatePlanVerificationError.stalePlanVerification(
                "Expected one exact availability binding for reviewed candidate plan content; found \(matches.count)."
            )
        }
        return binding
    }

    private func validateEvidence(
        plan: XcircuitePlanningCandidateDraft,
        planReference: ArtifactReference,
        verification: XcircuitePlanVerification,
        request: XcircuiteCandidatePlanRiskApprovalRequest
    ) throws {
        guard plan.runID == request.runID else {
            throw XcircuiteCandidatePlanVerificationError.runMismatch(
                expected: request.runID,
                actual: plan.runID
            )
        }
        guard verification.runID == request.runID else {
            throw XcircuiteCandidatePlanVerificationError.runMismatch(
                expected: request.runID,
                actual: verification.runID
            )
        }
        guard verification.planID == plan.planID,
              verification.problemID == plan.problemID,
              verification.candidatePlanRef == planReference,
              verification.artifactRefs.contains(planReference) else {
            throw XcircuiteCandidatePlanVerificationError.stalePlanVerification(
                "The retained verification does not bind the current candidate plan identity."
            )
        }
        guard verification.riskReviews.contains(where: {
            $0.requiredApprovals.contains(request.approvalID)
        }) else {
            throw XcircuiteCandidatePlanVerificationError.approvalRequirementNotFound(
                request.approvalID
            )
        }
    }
}
