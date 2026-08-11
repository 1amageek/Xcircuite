import Foundation
import CircuiteFoundation
import Testing
import Xcircuite
import XcircuiteFlowCLISupport
import DesignFlowKernel

extension XcircuiteCandidatePlanVerifierTests {
    @Test func runSelectedSuggestedActionRequiresExactVerificationArtifacts() async throws {
        let root = try makeTemporaryRoot("selected-action-verify-cli")
        defer { removeTemporaryRoot(root) }
        try await prepareRun(
            root: root,
            runID: "run-1",
            problem: makeDRCPlanningProblem()
        )
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let artifactStore = XcircuitePlanningArtifactStore(workspaceStore: store)
        _ = try await XcircuiteCandidatePlanGenerator(
            workspaceStore: store,
            artifactStore: artifactStore
        ).generateCandidatePlan(
            request: XcircuiteCandidatePlanGenerationRequest(runID: "run-1"),
            projectRoot: root
        )
        try await store.appendRunAction(
            FlowRunActionRecord(
                actionID: "selection-verify",
                runID: "run-1",
                actor: FlowRunActor(kind: .human, identifier: "reviewer-1"),
                actionKind: FlowRunSuggestedActionSelection.actionKind,
                status: .succeeded,
                context: FlowRunActionContext(suggestedAction: .init(
                    nextActionID: "verify-candidate-plan",
                    nextActionKind: "verifyPlanningCorrectness",
                    action: FlowRunSuggestedAction(
                        id: "verify-candidate-plan",
                        readiness: .ready,
                        operation: .verifyCandidatePlan(scope: .preExecution),
                        runID: "run-1",
                        reason: "Run preflight candidate-plan verification."
                    )
                ))
            )
        )

        do {
            _ = try await XcircuiteFlowCLICommand.run(
                arguments: [
                    "run-selected-suggested-action",
                    "--project-root",
                    root.path(percentEncoded: false),
                    "--run-id",
                    "run-1",
                ]
            )
            Issue.record("Semantic verification selection must not fabricate exact artifacts.")
        } catch let error as XcircuiteFlowCLIError {
            guard case .selectedSuggestedActionNotRunnable(let reason) = error else {
                Issue.record("Expected selected action rejection, received \(error).")
                return
            }
            #expect(reason.contains("exact typed dispatch request"))
        }
        let actions = try await XcircuiteWorkspaceStore(
            projectRoot: root
        ).loadRunActions(runID: "run-1")
        #expect(!actions.contains {
            $0.actionKind == "planning.verify-candidate-plan"
        })
    }

    @Test func runSelectedSuggestedActionDispatchesFeedbackAwareCandidatePlanGeneration() async throws {
        let root = try makeTemporaryRoot("selected-action-feedback-plan-cli")
        defer { removeTemporaryRoot(root) }
        try await prepareRun(
            root: root,
            runID: "run-1",
            problem: makeDRCPlanningProblem()
        )
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let rejectedPlansArtifact = try await XcircuitePlanningArtifactStore(
            workspaceStore: store
        ).appendRejectedPlan(
            XcircuiteRejectedPlanRecord(
                rejectionID: "rejection-1",
                runID: "run-1",
                problemID: "run-1-drc-repair-problem",
                planID: "run-1-rejected-plan",
                verificationMode: "database-bound",
                status: "rejected",
                sourceParameterCandidateIDs: [],
                failedStepIDs: ["step-1"],
                failedGateIDs: ["native-drc"],
                candidatePlanRef: try fixtureArtifactReference(
                    artifactID: XcircuitePlanningArtifactStore.candidatePlanArtifactID,
                    path: ".xcircuite/runs/run-1/planning/candidate-plan.json",
                    kind: .other,
                    format: .json
                ),
                planVerificationRef: try fixtureArtifactReference(
                    artifactID: XcircuitePlanningArtifactStore.planVerificationArtifactID,
                    path: ".xcircuite/runs/run-1/planning/plan-verification.json",
                    kind: .other,
                    format: .json
                ),
                artifactRefs: [],
                diagnostics: [
                    XcircuitePlanVerificationDiagnostic(
                        severity: "error",
                        code: "NATIVE_DRC_FAILED",
                        message: "Native DRC failed.",
                        gateID: "native-drc"
                    ),
                ],
                nextActions: ["repair-verification-gate:native-drc"]
            ),
            runID: "run-1",
            projectRoot: root
        )
        try await store.appendRunAction(
            FlowRunActionRecord(
                actionID: "selection-generate-with-feedback",
                runID: "run-1",
                actor: FlowRunActor(kind: .human, identifier: "reviewer-1"),
                actionKind: FlowRunSuggestedActionSelection.actionKind,
                status: .succeeded,
                context: FlowRunActionContext(suggestedAction: .init(
                    nextActionID: "generate-candidate-plan.with-rejected-feedback",
                    nextActionKind: "regenerateCandidatePlanWithFeedback",
                    action: FlowRunSuggestedAction(
                        id: "generate-candidate-plan.with-rejected-feedback",
                        readiness: .ready,
                        operation: .generateCandidatePlan(
                            rejectedPlansArtifactID:
                                rejectedPlansArtifact.reference.id.description
                        ),
                        runID: "run-1",
                        reason: "Regenerate planning/candidate-plan.json using feedback."
                    )
                ))
            )
        )

        let json = try await XcircuiteFlowCLICommand.run(
            arguments: [
                "run-selected-suggested-action",
                "--project-root",
                root.path(percentEncoded: false),
                "--run-id",
                "run-1",
            ]
        )
        let data = try #require(json.data(using: .utf8))
        let result = try JSONDecoder().decode(
            XcircuiteCandidatePlanGenerationResult.self,
            from: data
        )

        #expect(result.candidatePlanArtifact.path.hasPrefix(
            ".xcircuite/runs/run-1/planning/generated-candidate-plans/"
        ))
        #expect(result.candidatePlanArtifact.path.hasSuffix(
            "/\(result.candidatePlanArtifact.digest.hexadecimalValue).json"
        ))
        let trace = try #require(result.symbolicPlannerTrace)
        #expect(trace.rejectedPlansPath == ".xcircuite/runs/run-1/planning/rejected-plans.jsonl")
        #expect(trace.rejectedPlanFeedbackRecordCount == 1)
        #expect(trace.globalRejectedPlanFeedbackCount == 1)
    }

    @Test func runSelectedSuggestedActionRejectsInputDependentSelection() async throws {
        let root = try makeTemporaryRoot("selected-action-requires-input")
        defer { removeTemporaryRoot(root) }
        try await prepareRun(
            root: root,
            runID: "run-1",
            problem: makeDRCPlanningProblem()
        )
        try await XcircuiteWorkspaceStore(projectRoot: root).appendRunAction(
            FlowRunActionRecord(
                actionID: "selection-requires-input",
                runID: "run-1",
                actor: FlowRunActor(kind: .human, identifier: "reviewer-1"),
                actionKind: FlowRunSuggestedActionSelection.actionKind,
                status: .succeeded,
                context: FlowRunActionContext(suggestedAction: .init(
                    nextActionID: "validate-planning-problem.after-goal-edit",
                    nextActionKind: "repairPlanningCorrectness",
                    action: FlowRunSuggestedAction(
                        id: "validate-planning-problem.after-goal-edit",
                        readiness: .requiresInput,
                        operation: .validatePlanningProblem,
                        runID: "run-1",
                        reason: "Edit planning/problem.json goal atoms first."
                    )
                ))
            )
        )

        await #expect(throws: XcircuiteFlowCLIError.self) {
            try await XcircuiteFlowCLICommand.run(
                arguments: [
                    "run-selected-suggested-action",
                    "--project-root",
                    root.path(percentEncoded: false),
                    "--run-id",
                    "run-1",
                ]
            )
        }
    }

    @Test func runSelectedSuggestedActionRejectsMismatchedSemanticRun() async throws {
        let root = try makeTemporaryRoot("selected-action-mismatched-run")
        defer { removeTemporaryRoot(root) }
        try await prepareRun(
            root: root,
            runID: "run-1",
            problem: makeDRCPlanningProblem()
        )
        try await XcircuiteWorkspaceStore(projectRoot: root).appendRunAction(
            FlowRunActionRecord(
                actionID: "selection-mismatched-run",
                runID: "run-1",
                actor: FlowRunActor(kind: .human, identifier: "reviewer-1"),
                actionKind: FlowRunSuggestedActionSelection.actionKind,
                status: .succeeded,
                context: FlowRunActionContext(suggestedAction: .init(
                    nextActionID: "verify-candidate-plan",
                    nextActionKind: "verifyPlanningCorrectness",
                    action: FlowRunSuggestedAction(
                        id: "verify-candidate-plan",
                        readiness: .ready,
                        operation: .verifyCandidatePlan(scope: .preExecution),
                        runID: "other-run",
                        reason: "Verify the selected candidate plan."
                    )
                ))
            )
        )

        do {
            _ = try await XcircuiteFlowCLICommand.run(
                arguments: [
                    "run-selected-suggested-action",
                    "--project-root",
                    root.path(percentEncoded: false),
                    "--run-id",
                    "run-1",
                ]
            )
            Issue.record("Expected an action bound to another run to be rejected.")
        } catch let error as XcircuiteFlowCLIError {
            guard case .selectedSuggestedActionNotRunnable(let reason) = error else {
                Issue.record("Expected selected action rejection, got \(error).")
                return
            }
            #expect(reason.contains("run ID mismatch"))
        } catch {
            Issue.record("Expected CLI selected action error, got \(error).")
        }
    }
}
