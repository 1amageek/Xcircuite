import Foundation
import CircuiteFoundation
import DesignFlowKernel

extension XcircuiteCandidatePlanVerifier {
    func makeCorrectnessGateResults(
        plan: XcircuitePlanningCandidateDraft,
        candidatePlanArtifact: ArtifactReference,
        planningProblem: XcircuiteCircuitPlanningProblem?,
        planningProblemValidationArtifact: ArtifactReference?,
        actionDomainSnapshotArtifact: ArtifactReference?,
        stepResults: [XcircuitePlanVerificationStepResult],
        gateResults: [XcircuitePlanVerificationGateResult],
        goalCoverage: [XcircuiteSymbolicPlannerGoalCoverage],
        diagnostics: [XcircuitePlanVerificationDiagnostic],
        accepted: Bool,
        nextActions: [String]
    ) -> [XcircuitePlanningCorrectnessGateResult] {
        [
            problemValidationCorrectnessGate(
                planningProblem: planningProblem,
                planningProblemValidationArtifact: planningProblemValidationArtifact
            ),
            actionDomainBindingCorrectnessGate(
                actionDomainSnapshotArtifact: actionDomainSnapshotArtifact,
                stepResults: stepResults
            ),
            plannerReplayCorrectnessGate(
                candidatePlanArtifact: candidatePlanArtifact,
                stepResults: stepResults,
                goalCoverage: goalCoverage,
                diagnostics: diagnostics
            ),
            databaseBoundVerificationCorrectnessGate(),
            feedbackClosureCorrectnessGate(
                plan: plan,
                stepResults: stepResults,
                gateResults: gateResults,
                goalCoverage: goalCoverage,
                accepted: accepted,
                nextActions: nextActions
            ),
        ]
    }

    func problemValidationCorrectnessGate(
        planningProblem: XcircuiteCircuitPlanningProblem?,
        planningProblemValidationArtifact: ArtifactReference?
    ) -> XcircuitePlanningCorrectnessGateResult {
        if let planningProblemValidationArtifact {
            return XcircuitePlanningCorrectnessGateResult(
                gateID: "problem-validation",
                status: "passed",
                summary: "Translated planning problem has a persisted validation artifact.",
                evidenceArtifactIDs: artifactIDs([planningProblemValidationArtifact])
            )
        }
        if planningProblem != nil {
            let diagnostic = correctnessGateDiagnostic(
                severity: "warning",
                code: "planning-problem-validation-missing",
                message: "Plan verification loaded a planning problem, but planning/problem-validation.json was not registered in the run manifest."
            )
            return XcircuitePlanningCorrectnessGateResult(
                gateID: "problem-validation",
                status: "not-evaluated",
                summary: "Planning problem exists, but validation evidence is missing.",
                evidenceArtifactIDs: [XcircuitePlanningArtifactStore.problemArtifactID],
                diagnostics: [diagnostic],
                nextActions: ["validate-planning-problem"]
            )
        }
        let diagnostic = correctnessGateDiagnostic(
            severity: "warning",
            code: "planning-problem-missing",
            message: "Plan verification could not load the source planning problem, so translation correctness was not evaluated."
        )
        return XcircuitePlanningCorrectnessGateResult(
            gateID: "problem-validation",
            status: "not-evaluated",
            summary: "No source planning problem was available for translation validation.",
            diagnostics: [diagnostic],
            nextActions: ["generate-or-attach-planning-problem"]
        )
    }

    func actionDomainBindingCorrectnessGate(
        actionDomainSnapshotArtifact: ArtifactReference?,
        stepResults: [XcircuitePlanVerificationStepResult]
    ) -> XcircuitePlanningCorrectnessGateResult {
        let bindingCodes: Set<String> = [
            "unsupported-action-domain",
            "unsupported-operation",
            "operation-not-registered-mutation",
            "operation-not-implemented",
            "action-domain-maturity-mismatch",
            "unbound-operation-input-refs",
            "unproven-operation-preconditions",
        ]
        let bindingDiagnostics = stepResults.flatMap(\.diagnostics).filter {
            bindingCodes.contains($0.code)
        }
        if bindingDiagnostics.isEmpty {
            return XcircuitePlanningCorrectnessGateResult(
                gateID: "action-domain-binding",
                status: "passed",
                summary: "Candidate steps bind to declared action-domain operations.",
                evidenceArtifactIDs: artifactIDs([actionDomainSnapshotArtifact].compactMap { $0 })
            )
        }
        return XcircuitePlanningCorrectnessGateResult(
            gateID: "action-domain-binding",
            status: "blocked",
            summary: "At least one candidate step does not bind to an implemented action-domain operation.",
            evidenceArtifactIDs: artifactIDs([actionDomainSnapshotArtifact].compactMap { $0 }),
            diagnostics: bindingDiagnostics,
            nextActions: unique(bindingDiagnostics.flatMap { nextActions(for: $0) })
        )
    }

    func plannerReplayCorrectnessGate(
        candidatePlanArtifact: ArtifactReference,
        stepResults: [XcircuitePlanVerificationStepResult],
        goalCoverage: [XcircuiteSymbolicPlannerGoalCoverage],
        diagnostics: [XcircuitePlanVerificationDiagnostic]
    ) -> XcircuitePlanningCorrectnessGateResult {
        let missingGoalDiagnostics = diagnostics.filter { $0.code == "missing-goal-atom" }
        if !missingGoalDiagnostics.isEmpty {
            return XcircuitePlanningCorrectnessGateResult(
                gateID: "planner-replay",
                status: "blocked",
                summary: "Symbolic replay did not cover all declared objective goal atoms.",
                evidenceArtifactIDs: [candidatePlanArtifact.artifactID],
                diagnostics: missingGoalDiagnostics,
                nextActions: unique(missingGoalDiagnostics.flatMap { nextActions(for: $0) })
            )
        }
        if stepResults.isEmpty || goalCoverage.isEmpty || goalCoverage.allSatisfy({ $0.status == "not-declared" }) {
            let diagnostic = correctnessGateDiagnostic(
                severity: "warning",
                code: "planner-replay-goals-not-declared",
                message: "Symbolic replay could not prove objective coverage because explicit goal atoms were not available."
            )
            return XcircuitePlanningCorrectnessGateResult(
                gateID: "planner-replay",
                status: "not-evaluated",
                summary: "No explicit symbolic goals were available for replay coverage.",
                evidenceArtifactIDs: [candidatePlanArtifact.artifactID],
                diagnostics: [diagnostic],
                nextActions: ["add-objective-goal-atoms"]
            )
        }
        return XcircuitePlanningCorrectnessGateResult(
            gateID: "planner-replay",
            status: "passed",
            summary: "Symbolic replay covered declared objective goal atoms.",
            evidenceArtifactIDs: [candidatePlanArtifact.artifactID]
        )
    }

    func databaseBoundVerificationCorrectnessGate()
        -> XcircuitePlanningCorrectnessGateResult {
        let diagnostic = correctnessGateDiagnostic(
            severity: "warning",
            code: "database-bound-verification-required",
            message: "Symbolic preflight cannot satisfy candidate verification requirements."
        )
        return XcircuitePlanningCorrectnessGateResult(
            gateID: "database-bound-verification",
            status: "pending",
            summary: "A schema-v2 candidate must be verified through XcircuiteVerificationDispatcher.",
            diagnostics: [diagnostic],
            nextActions: ["build-database-bound-candidate", "dispatch-candidate-verification"]
        )
    }

    func feedbackClosureCorrectnessGate(
        plan: XcircuitePlanningCandidateDraft,
        stepResults: [XcircuitePlanVerificationStepResult],
        gateResults: [XcircuitePlanVerificationGateResult],
        goalCoverage: [XcircuiteSymbolicPlannerGoalCoverage],
        accepted: Bool,
        nextActions: [String]
    ) -> XcircuitePlanningCorrectnessGateResult {
        if accepted {
            return XcircuitePlanningCorrectnessGateResult(
                gateID: "feedback-closure",
                status: "passed",
                summary: "Plan is accepted, so no rejected-plan feedback is required.",
                evidenceArtifactIDs: [XcircuitePlanningArtifactStore.planVerificationArtifactID]
            )
        }
        let hasRejectedOrBlockedEvidence = stepResults.contains { $0.status == "failed" || $0.status == "blocked" }
            || gateResults.contains { $0.status == "failed" || $0.status == "blocked" }
            || goalCoverage.contains { $0.status == "missing" }
            || !plan.unresolvedObjectives.isEmpty
        if hasRejectedOrBlockedEvidence {
            let status = nextActions.isEmpty ? "blocked" : "passed"
            let diagnostic = correctnessGateDiagnostic(
                severity: status == "passed" ? "info" : "warning",
                code: "rejected-plan-feedback-captured",
                message: "Verification captured rejected or blocked plan evidence for feedback-aware candidate generation."
            )
            return XcircuitePlanningCorrectnessGateResult(
                gateID: "feedback-closure",
                status: status,
                summary: "Rejected or blocked plan evidence is available for the next planning iteration.",
                evidenceArtifactIDs: [
                    XcircuitePlanningArtifactStore.planVerificationArtifactID,
                    XcircuitePlanningArtifactStore.rejectedPlansArtifactID,
                ],
                diagnostics: [diagnostic],
                nextActions: nextActions
            )
        }
        return XcircuitePlanningCorrectnessGateResult(
            gateID: "feedback-closure",
            status: "pending",
            summary: "Plan is not accepted yet, but no rejected feedback is available.",
            evidenceArtifactIDs: [XcircuitePlanningArtifactStore.planVerificationArtifactID],
            nextActions: nextActions
        )
    }

    func correctnessGateDiagnostic(
        severity: String,
        code: String,
        message: String
    ) -> XcircuitePlanVerificationDiagnostic {
        XcircuitePlanVerificationDiagnostic(
            severity: severity,
            code: code,
            message: message
        )
    }

    func artifactIDs(_ references: [ArtifactReference]) -> [String] {
        uniqueStrings(references.map { $0.id.description })
    }

    func makeNextActions(
        plan: XcircuitePlanningCandidateDraft,
        stepResults: [XcircuitePlanVerificationStepResult],
        gateResults: [XcircuitePlanVerificationGateResult],
        riskReviews: [XcircuitePlanRiskReview] = [],
        goalCoverage: [XcircuiteSymbolicPlannerGoalCoverage] = []
    ) -> [String] {
        var actions: [String] = []
        actions.append(contentsOf: plan.unresolvedObjectives.map { "add-candidate-action:\($0)" })
        actions.append(contentsOf: XcircuiteCandidatePlanRiskReviewer().nextActions(from: riskReviews))
        actions.append(contentsOf: goalCoverage.filter { !$0.missingGoalAtoms.isEmpty }.map {
            "revise-plan-to-cover-goals:\($0.objectiveID)"
        })
        actions.append(contentsOf: stepResults.flatMap { step in
            step.diagnostics.flatMap { nextActions(for: $0) }
        })
        actions.append(contentsOf: gateResults.flatMap { nextActions(for: $0) })

        var seen: Set<String> = []
        return actions.filter { action in
            guard !seen.contains(action) else {
                return false
            }
            seen.insert(action)
            return true
        }
    }

    func nextActions(
        for diagnostic: XcircuitePlanVerificationDiagnostic
    ) -> [String] {
        switch diagnostic.code {
        case "operation-not-registered-mutation":
            return ["select-registered-mutation-operation"]
        case "operation-not-implemented":
            return [diagnostic.message.replacingOccurrences(
                of: "operation-not-implemented:",
                with: "implement-operation:"
            )]
        case "unsupported-action-domain", "unsupported-operation":
            return ["revise-plan-to-supported-action"]
        case "action-domain-maturity-mismatch":
            return ["refresh-action-domain-snapshot"]
        case "unbound-operation-input-refs":
            let refs = diagnostic.message
                .split(separator: ":")
                .last?
                .split(separator: ",") ?? []
            return refs.map { "bind-operation-input-ref:\($0)" }
        case "unproven-operation-preconditions":
            let preconditions = diagnostic.message
                .split(separator: ":")
                .last?
                .split(separator: ",") ?? []
            return preconditions.map { "prove-operation-precondition:\($0)" }
        case "missing-input-refs":
            let refs = diagnostic.message
                .replacingOccurrences(of: "missing-input-refs:", with: "")
                .split(separator: ",")
            return refs.map { "provide-input-ref:\($0)" }
        case "invalid-artifact-reference":
            return ["provide-valid-artifact-reference"]
        case "missing-goal-atom":
            let parts = diagnostic.message.split(separator: ":")
            guard parts.count >= 2 else {
                return ["revise-plan-to-cover-goals"]
            }
            return ["revise-plan-to-cover-goals:\(parts[1])"]
        default:
            return []
        }
    }

    func nextActions(
        for gateResult: XcircuitePlanVerificationGateResult
    ) -> [String] {
        guard gateResult.required else {
            return []
        }
        switch gateResult.status {
        case "pending":
            return ["run-verification-gate:\(gateResult.gateID)"]
        case "blocked" where gateResult.gateID == "approval-gate":
            return ["request-human-approval:\(gateResult.gateID)"]
        case "blocked":
            if gateResult.diagnostics.contains(where: { $0.code == "gate-input-missing" }) {
                return ["provide-gate-input:\(gateResult.gateID)"]
            }
            return ["unblock-verification-gate:\(gateResult.gateID)"]
        case "failed":
            return ["repair-verification-gate:\(gateResult.gateID)"]
        default:
            return []
        }
    }

    func verificationStatus(for verification: XcircuitePlanVerification) -> String {
        if verification.correctnessGateResults.contains(where: { $0.status == "blocked" }) {
            return "blocked"
        }
        if verification.correctnessGateResults.contains(where: { $0.status == "failed" }) {
            return "rejected"
        }
        if verification.accepted {
            return "accepted"
        }
        if verification.stepResults.contains(where: { $0.status == "blocked" })
            || verification.gateResults.contains(where: { $0.status == "blocked" })
            || verification.diagnostics.contains(where: { $0.code == "missing-goal-atom" }) {
            return "blocked"
        }
        if verification.stepResults.contains(where: { $0.status == "failed" })
            || verification.gateResults.contains(where: { $0.status == "failed" }) {
            return "rejected"
        }
        return "requires-verification"
    }
}
