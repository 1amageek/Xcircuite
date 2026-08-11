import Foundation
import DesignFlowKernel
import CircuiteFoundation

public struct XcircuiteCandidatePlanVerifier: Sendable {
    let workspaceStore: XcircuiteWorkspaceStore
    let artifactStore: XcircuitePlanningArtifactStore
    let symbolicPlannerContract: XcircuiteSymbolicPlannerContract

    public init(
        workspaceStore: XcircuiteWorkspaceStore,
        artifactStore: XcircuitePlanningArtifactStore
    ) {
        self.workspaceStore = workspaceStore
        self.artifactStore = artifactStore
        self.symbolicPlannerContract = XcircuiteSymbolicPlannerContract()
    }

    public func verifyCandidatePlan(
        request: XcircuiteCandidatePlanVerificationRequest,
        projectRoot: URL
    ) async throws -> XcircuiteCandidatePlanVerificationResult {
        guard request.verificationMode != "post-execution" else {
            throw XcircuiteCandidatePlanVerificationError
                .databaseBoundVerificationRequired
        }
        try FlowIdentifierValidator().validate(request.runID, kind: .runID)
        let ledger = try await workspaceStore.loadAttestedRunLedger(runID: request.runID)
        let manifest = ledger.runManifest
        let currentCandidatePlanRef = try await requiredCandidatePlanBinding(
            explicitBinding: request.candidatePlanArtifact,
            manifest: manifest,
            runID: request.runID
        )
        let plan: XcircuitePlanningCandidateDraft = try await decodeRetainedArtifact(
            currentCandidatePlanRef,
            as: XcircuitePlanningCandidateDraft.self
        )
        guard plan.runID == request.runID else {
            throw XcircuiteCandidatePlanVerificationError.runMismatch(
                expected: request.runID,
                actual: plan.runID
            )
        }
        let candidatePlanBinding = try await artifactStore.persistCandidatePlanSnapshot(
            plan,
            runID: request.runID,
            projectRoot: projectRoot
        )
        let candidatePlanRef = candidatePlanBinding.reference
        let planningProblem = try await loadPlanningProblem(
            for: plan,
            manifest: manifest
        )
        let planningProblemValidationRef = manifest.artifacts.first {
            $0.artifactID == XcircuitePlanningArtifactStore.planningProblemValidationArtifactID
        }
        let approvals = try await validatedRiskApprovals(
            in: ledger,
            for: plan,
            candidatePlanReference: candidatePlanRef
        )
        let actionDomainContext = try await loadRequiredActionDomainSnapshot(
            manifest: manifest,
            runID: request.runID,
            projectRoot: projectRoot
        )

        let verification = await makePlanVerification(
            plan: plan,
            candidatePlanArtifact: candidatePlanBinding,
            actionDomainSnapshotArtifact: actionDomainContext.reference,
            actionDomainSnapshot: actionDomainContext.snapshot,
            planningProblemValidationArtifact: planningProblemValidationRef,
            planningProblem: planningProblem,
            approvals: approvals,
            verificationMode: request.verificationMode,
            projectRoot: projectRoot
        )
        let verificationRef = try await artifactStore.persistPlanVerification(
            verification,
            runID: request.runID,
            projectRoot: projectRoot
        )
        let status = verificationStatus(for: verification)
        let rejectedPlansRef = try await persistRejectedPlanIfNeeded(
            status: status,
            verification: verification,
            candidatePlanRef: candidatePlanRef,
            verificationRef: verificationRef,
            projectRoot: projectRoot
        )
        try await appendActionRecord(
            verification: verification,
            candidatePlanRef: candidatePlanRef,
            verificationRef: verificationRef.reference
        )

        return XcircuiteCandidatePlanVerificationResult(
            status: status,
            runID: request.runID,
            problemID: plan.problemID,
            planID: plan.planID,
            accepted: verification.accepted,
            candidatePlanPath: candidatePlanBinding.path,
            planVerificationArtifact: verificationRef,
            rejectedPlansArtifact: rejectedPlansRef,
            nextActions: verification.nextActions
        )
    }

    public func makePlanVerification(
        plan: XcircuitePlanningCandidateDraft,
        candidatePlanArtifact: FlowArtifactBinding,
        actionDomainSnapshotArtifact: FlowArtifactBinding? = nil,
        actionDomainSnapshot: XcircuitePlanningActionDomainSnapshot? = nil,
        planningProblemValidationArtifact: FlowArtifactBinding? = nil,
        planningProblem: XcircuiteCircuitPlanningProblem? = nil,
        approvals: [FlowApprovalRecord] = [],
        verificationMode: String = "preflight",
        projectRoot: URL? = nil
    ) async -> XcircuitePlanVerification {
        let symbolicSummary = symbolicVerificationSummary(
            for: plan,
            actionDomainSnapshot: actionDomainSnapshot,
            planningProblem: planningProblem
        )
        let stepResults = symbolicSummary.stepResults
        let goalCoverage = goalCoverage(
            for: planningProblem?.objectives ?? [],
            finalSymbolicState: symbolicSummary.finalSymbolicState
        )
        let missingGoalAtoms = missingGoalAtomRefs(from: goalCoverage)
        let riskReviewer = XcircuiteCandidatePlanRiskReviewer()
        let riskReviews = riskReviewer.riskReviews(for: plan, approvals: approvals)
        let artifactBindings = uniqueArtifactBindings(
            [candidatePlanArtifact]
            + [actionDomainSnapshotArtifact, planningProblemValidationArtifact].compactMap { $0 }
        )
        let gateResults = await makeGateResults(
            plan: plan,
            stepResults: stepResults,
            riskReviews: riskReviews,
            artifactBindings: artifactBindings,
            projectRoot: projectRoot
        )
        let diagnostics = planDiagnostics(for: plan, stepResults: stepResults)
            + riskReviewer.blockingDiagnostics(from: riskReviews)
            + goalCoverageDiagnostics(from: goalCoverage)
            + gateResults.flatMap(\.diagnostics)
        let nextActions = unique(
            makeNextActions(
                plan: plan,
                stepResults: stepResults,
                gateResults: gateResults,
                riskReviews: riskReviews,
                goalCoverage: goalCoverage
            )
        )
        let accepted = stepResults.allSatisfy { $0.status == "preflight-passed" }
            && gateResults.filter(\.required).allSatisfy { $0.status == "passed" }
            && !riskReviewer.blocksExecution(riskReviews)
            && !goalCoverage.contains(where: { $0.status == "missing" })
            && plan.unresolvedObjectives.isEmpty
        let correctnessGateResults = makeCorrectnessGateResults(
            plan: plan,
            candidatePlanArtifact: candidatePlanArtifact.reference,
            planningProblem: planningProblem,
            planningProblemValidationArtifact: planningProblemValidationArtifact?.reference,
            actionDomainSnapshotArtifact: actionDomainSnapshotArtifact?.reference,
            stepResults: stepResults,
            gateResults: gateResults,
            goalCoverage: goalCoverage,
            diagnostics: diagnostics,
            accepted: accepted,
            nextActions: nextActions
        )

        return XcircuitePlanVerification(
            problemID: plan.problemID,
            planID: plan.planID,
            runID: plan.runID,
            verificationMode: verificationMode,
            candidatePlanRef: candidatePlanArtifact.reference,
            stepResults: stepResults,
            gateResults: gateResults,
            correctnessGateResults: correctnessGateResults,
            riskReviews: riskReviews,
            artifactBindings: artifactBindings,
            initialSymbolicState: symbolicSummary.initialSymbolicState,
            finalSymbolicState: symbolicSummary.finalSymbolicState,
            goalCoverageStatus: goalCoverageStatus(from: goalCoverage),
            goalCoverage: goalCoverage,
            missingGoalAtoms: missingGoalAtoms,
            diagnostics: diagnostics,
            accepted: accepted,
            nextActions: nextActions
        )
    }
}
