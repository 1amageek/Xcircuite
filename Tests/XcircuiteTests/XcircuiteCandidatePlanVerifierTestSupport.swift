import Foundation
import CircuiteFoundation
import DesignFlowKernel
import Testing
@testable import Xcircuite

extension XcircuiteCandidatePlanVerifierTests {
    func makeTemporaryRoot(_ name: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "XcircuiteCandidatePlanVerifierTests-\(name)-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        return root
    }

    func removeTemporaryRoot(_ root: URL) {
        guard FileManager.default.fileExists(atPath: root.path()) else {
            return
        }
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record("Failed to remove temporary root: \(error)")
        }
    }

    func makeVerifier(
        root: URL = FileManager.default.temporaryDirectory
    ) throws -> XcircuiteCandidatePlanVerifier {
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        return XcircuiteCandidatePlanVerifier(
            workspaceStore: store,
            artifactStore: XcircuitePlanningArtifactStore(workspaceStore: store)
        )
    }

    func prepareRun(
        root: URL,
        runID: String,
        problem: XcircuiteCircuitPlanningProblem
    ) async throws {
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.ensureWorkspace()
        try await prepareTestRun(runID: runID, store: store)
        let artifactStore = XcircuitePlanningArtifactStore(workspaceStore: store)
        _ = try await artifactStore.persistPlanningProblem(
            problem,
            runID: runID,
            projectRoot: root
        )
        _ = try await artifactStore.persistActionDomainSnapshot(
            runID: runID,
            projectRoot: root
        )
    }

    func makeSingleStepPlan(
        runID: String,
        domainID: String,
        operationID: String,
        maturity: XcircuiteOperationMaturity
    ) -> XcircuitePlanningCandidateDraft {
        XcircuitePlanningCandidateDraft(
            planID: "\(runID)-candidate-plan-1",
            problemID: "\(runID)-problem",
            runID: runID,
            strategy: "symbolic-planner-contract-test",
            executionReadiness: "ready",
            sourceProblemRef: XcircuitePlanningReference(
                refID: "planning-problem",
                kind: "planning-problem",
                path: ".xcircuite/runs/\(runID)/planning/problem.json",
                artifactID: XcircuitePlanningArtifactStore.problemArtifactID
            ),
            steps: [
                XcircuiteCandidatePlanStep(
                    stepID: "\(runID)-candidate-plan-1-step-1",
                    order: 1,
                    actionID: "candidate-action-1",
                    domainID: domainID,
                    operationID: operationID,
                    maturity: maturity,
                    readiness: "ready",
                    sourceObjectiveIDs: ["objective-1"],
                    requiredInputRefs: [],
                    missingInputRefs: [],
                    verificationGates: ["artifact-integrity"],
                    reason: "Verify symbolic planner action-domain contract.",
                    parameterHints: [:],
                    blockers: []
                ),
            ],
            verificationGates: [
                XcircuitePlanningVerificationGate(
                    gateID: "artifact-integrity",
                    required: true,
                    description: "Candidate plan and action-domain artifacts must be auditable."
                ),
            ],
            constraints: [],
            unresolvedObjectives: [],
            blockers: []
        )
    }

    func makeDRCPlanningProblem() -> XcircuiteCircuitPlanningProblem {
        XcircuiteCircuitPlanningProblem(
            problemID: "run-1-drc-repair-problem",
            runID: "run-1",
            sourceRefs: [
                XcircuitePlanningReference(
                    refID: "drc-summary",
                    kind: "drc-summary",
                    path: ".xcircuite/runs/run-1/stages/007-drc/raw/drc-summary.json",
                    artifactID: "drc-summary"
                ),
            ],
            initialStateRefs: [
                XcircuitePlanningReference(
                    refID: "layout-ref",
                    kind: "layout",
                    path: ".xcircuite/runs/run-1/stages/006-layout/raw/layout.gds"
                ),
            ],
            objectives: [
                XcircuitePlanningObjective(
                    objectiveID: "drc-m1-width-1",
                    kind: "satisfy",
                    domain: "drc",
                    priority: "error",
                    sourceRefIDs: ["drc-summary"],
                    target: "no-active-violations-for-bucket",
                    currentValue: .scalar(1),
                    requiredValue: .scalar(0),
                    description: "Repair M1 width violation."
                ),
            ],
            constraints: [
                XcircuitePlanningConstraint(
                    constraintID: "drc-must-pass",
                    kind: "verification",
                    severity: "error",
                    description: "The candidate must pass DRC.",
                    sourceRefIDs: ["drc-summary"]
                ),
            ],
            actionDomainRefs: ["drc-signoff", "layout-edit", "lvs-signoff"],
            candidateActions: [
                XcircuitePlanningCandidateAction(
                    actionID: "layout-add-rect-1",
                    domainID: "layout-edit",
                    operationID: "layout.add-rect",
                    maturity: "implemented",
                    reason: "Apply a concrete layout edit family.",
                    sourceObjectiveIDs: ["drc-m1-width-1"],
                    requiredInputRefs: ["layout-ref"],
                    verificationGates: ["artifact-integrity", "native-drc", "native-lvs"],
                    parameterHints: ["ruleID": .text("M1.width")]
                ),
            ],
            costModel: XcircuitePlanningCostModel(
                strategy: "minimize-risk-then-churn",
                terms: []
            ),
            verificationGates: [
                XcircuitePlanningVerificationGate(
                    gateID: "native-drc",
                    required: true,
                    description: "Candidate must pass DRC."
                ),
            ],
            resumeContract: XcircuitePlanningResumeContract(
                mode: "run-ledger",
                requiredArtifacts: ["planning/problem.json"],
                blockedStates: ["candidate-rejected"]
            )
        )
    }

    func makeRetainedPlanningProblem(
        for plan: XcircuitePlanningCandidateDraft
    ) -> XcircuiteCircuitPlanningProblem {
        XcircuiteCircuitPlanningProblem(
            problemID: plan.problemID,
            runID: plan.runID,
            sourceRefs: [],
            initialStateRefs: [],
            riskClassifications: plan.riskClassifications,
            objectives: [],
            constraints: plan.constraints,
            actionDomainRefs: Array(Set(plan.steps.map(\.domainID))).sorted(),
            candidateActions: plan.steps.map { step in
                XcircuitePlanningCandidateAction(
                    actionID: step.actionID,
                    domainID: step.domainID,
                    operationID: step.operationID,
                    maturity: step.maturity,
                    reason: step.reason,
                    sourceObjectiveIDs: step.sourceObjectiveIDs,
                    requiredInputRefs: step.requiredInputRefs,
                    verificationGates: step.verificationGates,
                    parameterHints: step.parameterHints
                )
            },
            costModel: XcircuitePlanningCostModel(
                strategy: "minimize-risk-then-churn",
                terms: []
            ),
            verificationGates: plan.verificationGates,
            resumeContract: XcircuitePlanningResumeContract(
                mode: "run-ledger",
                requiredArtifacts: [
                    XcircuitePlanningArtifactStore.problemRelativePath,
                ],
                blockedStates: ["candidate-rejected"]
            )
        )
    }

    func makeLVSPlanningProblem() -> XcircuiteCircuitPlanningProblem {
        XcircuiteCircuitPlanningProblem(
            problemID: "run-2-lvs-repair-problem",
            runID: "run-2",
            sourceRefs: [
                XcircuitePlanningReference(
                    refID: "lvs-summary",
                    kind: "lvs-summary",
                    path: ".xcircuite/runs/run-2/stages/008-lvs/raw/lvs-summary.json",
                    artifactID: "lvs-summary"
                ),
            ],
            initialStateRefs: [
                XcircuitePlanningReference(
                    refID: "schematic-netlist-ref",
                    kind: "schematic-netlist",
                    path: "circuits/top.spice"
                ),
            ],
            objectives: [
                XcircuitePlanningObjective(
                    objectiveID: "lvs-model-policy-1",
                    kind: "satisfy",
                    domain: "lvs",
                    priority: "error",
                    sourceRefIDs: ["lvs-summary"],
                    target: "layout-and-schematic-equivalent-for-bucket",
                    currentValue: .scalar(1),
                    requiredValue: .scalar(0),
                    description: "Repair model policy mismatch."
                ),
            ],
            constraints: [
                XcircuitePlanningConstraint(
                    constraintID: "policy-repair-approval",
                    kind: "human-approval",
                    severity: "warning",
                    description: "Policy repair requires approval.",
                    sourceRefIDs: ["lvs-summary"]
                ),
            ],
            actionDomainRefs: ["lvs-signoff"],
            candidateActions: [
                XcircuitePlanningCandidateAction(
                    actionID: "lvs-policy-1",
                    domainID: "lvs-signoff",
                    operationID: "lvs.policy-repair",
                    maturity: "implemented",
                    reason: "Resolve model equivalence through an auditable policy update.",
                    sourceObjectiveIDs: ["lvs-model-policy-1"],
                    requiredInputRefs: ["lvs-summary", "schematic-netlist-ref"],
                    verificationGates: ["approval-gate", "native-lvs"]
                ),
            ],
            costModel: XcircuitePlanningCostModel(
                strategy: "minimize-risk-then-churn",
                terms: []
            ),
            verificationGates: [
                XcircuitePlanningVerificationGate(
                    gateID: "approval-gate",
                    required: true,
                    description: "Policy repair requires approval."
                ),
            ],
            resumeContract: XcircuitePlanningResumeContract(
                mode: "run-ledger",
                requiredArtifacts: ["planning/problem.json"],
                blockedStates: ["approval-required"]
            )
        )
    }
}
