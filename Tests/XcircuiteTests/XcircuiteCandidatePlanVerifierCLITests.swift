import Foundation
import DesignDatabaseCore
import CircuiteFoundation
import Testing
import Xcircuite
import XcircuiteFlowCLISupport
import DesignFlowKernel

extension XcircuiteCandidatePlanVerifierTests {
    private func prepareLayoutPlanningRun(root: URL) async throws -> XcircuiteWorkspaceStore {
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.ensureWorkspace()
        try await prepareTestRun(runID: "run-1", store: store)
        let spec = XcircuiteFlowRuntimeSpec(executors: [
            .nativeDRC(.init(stageID: "drc.native", layoutPath: "layout.gds", topCell: "TOP")),
            .nativeLVS(.init(
                stageID: "signoff.lvs",
                layoutGDSPath: "layout.gds",
                schematicNetlistPath: "schematic.spice",
                topCell: "TOP"
            )),
        ])
        let registry = try spec.makeOperationRegistry(mutationInputReader: store)
        let facet = try DesignFacetID(rawValue: "layout.physical")
        let key = XcircuiteCanonicalMutationRegistrations.operationKey(for: facet)
        try #require(registry.isCandidateMutationExecutable(key))
        var problem = makeDRCPlanningProblem()
        problem.actionDomainRefs = ["drc-signoff", key.domainID, "lvs-signoff"]
        problem.candidateActions = [XcircuitePlanningCandidateAction(
            actionID: "replace-layout",
            domainID: key.domainID,
            operationID: key.operationID,
            maturity: registry.projectedMaturity(for: key),
            reason: "Propose a revised layout for DRC and LVS verification.",
            sourceObjectiveIDs: problem.objectives.map(\.objectiveID),
            requiredInputRefs: ["layout-ref"],
            verificationGates: ["artifact-integrity", "native-drc", "native-lvs"]
        )]
        let artifacts = XcircuitePlanningArtifactStore(
            workspaceStore: store,
            snapshotBuilder: XcircuiteActionDomainSnapshotBuilder(operationRegistry: registry)
        )
        _ = try await artifacts.persistPlanningProblem(problem, runID: "run-1", projectRoot: root)
        _ = try await artifacts.persistActionDomainSnapshot(runID: "run-1", projectRoot: root)
        return store
    }

    @Test func runSelectedSuggestedActionRequiresExactVerificationArtifacts() async throws {
        let root = try makeTemporaryRoot("selected-action-verify-cli")
        defer { removeTemporaryRoot(root) }
        let store = try await prepareLayoutPlanningRun(root: root)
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

    @Test(arguments: [true, false])
    func runSelectedSuggestedActionDispatchesFeedbackAwareCandidatePlanGeneration(
        byContentID: Bool
    ) async throws {
        let root = try makeTemporaryRoot("selected-action-feedback-plan-cli")
        defer { removeTemporaryRoot(root) }
        let store = try await prepareLayoutPlanningRun(root: root)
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
                                byContentID ? rejectedPlansArtifact.reference.id.description
                                    : rejectedPlansArtifact.logicalID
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
        let draft = try await store.readJSON(
            XcircuitePlanningCandidateDraft.self,
            from: result.candidatePlanArtifact
        )
        #expect(draft.steps.map(\.operationID) == ["canonical.replace.layout.physical"])
        let trace = try #require(result.symbolicPlannerTrace)
        #expect(trace.rejectedPlansPath == ".xcircuite/runs/run-1/planning/rejected-plans.jsonl")
        #expect(trace.rejectedPlanFeedbackRecordCount == 1)
        #expect(trace.globalRejectedPlanFeedbackCount == 1)

        let generator = XcircuiteCandidatePlanGenerator(
            workspaceStore: store,
            artifactStore: XcircuitePlanningArtifactStore(workspaceStore: store)
        )
        do {
            _ = try await generator.generateCandidatePlan(
                request: .init(
                    runID: "run-1",
                    rejectedPlansArtifactID: rejectedPlansArtifact.logicalID,
                    rejectedPlansPath: "other-history.jsonl"
                ),
                projectRoot: root
            )
            Issue.record("The feedback ID and path must identify the same binding.")
        } catch let error as XcircuiteCandidatePlanGenerationError {
            guard case .artifactNotFound(_, let id) = error else { throw error }
            #expect(id == rejectedPlansArtifact.logicalID)
        }
        let path = root.appending(path: rejectedPlansArtifact.path)
        try Data("altered".utf8).write(to: path)
        do {
            _ = try await generator.generateCandidatePlan(
                request: .init(
                    runID: "run-1",
                    rejectedPlansArtifactID: byContentID ? rejectedPlansArtifact.reference.id.description : nil,
                    rejectedPlansPath: byContentID ? nil : rejectedPlansArtifact.path
                ),
                projectRoot: root
            )
            Issue.record("A retained rejection log must be verified before scoring.")
        } catch let error as XcircuiteCandidatePlanGenerationError {
            guard case .artifactIntegrityFailed(let location, let status, _) = error else {
                throw error
            }
            #expect(location == rejectedPlansArtifact.path)
            #expect(status == .byteCountMismatch)
        }
    }

    @Test func missingExplicitFeedbackDoesNotPublishDraft() async throws {
        let root = try makeTemporaryRoot("missing-explicit-rejection")
        defer { removeTemporaryRoot(root) }
        let store = try await prepareLayoutPlanningRun(root: root)
        let generator = XcircuiteCandidatePlanGenerator(
            workspaceStore: store,
            artifactStore: XcircuitePlanningArtifactStore(workspaceStore: store)
        )
        do {
            _ = try await generator.generateCandidatePlan(
                request: .init(runID: "run-1", rejectedPlansArtifactID: "missing-rejection"),
                projectRoot: root
            )
            Issue.record("An explicit unknown feedback ID must not generate a plan.")
        } catch let error as XcircuiteCandidatePlanGenerationError {
            guard case .artifactNotFound(let runID, let artifactID) = error else { throw error }
            #expect(runID == "run-1")
            #expect(artifactID == "missing-rejection")
        }
        let manifest = try await store.loadRunManifest(runID: "run-1")
        #expect(!manifest.artifacts.contains {
            $0.path.contains("/generated-candidate-plans/")
        })
    }

    @Test func ambiguousRejectionHistoryCannotSelectAnArbitrarySnapshot() async throws {
        let root = try makeTemporaryRoot("ambiguous-rejection")
        defer { removeTemporaryRoot(root) }
        let store = try await prepareLayoutPlanningRun(root: root)
        let logicalID = XcircuitePlanningArtifactStore.rejectedPlansArtifactID
        for name in ["first", "second"] {
            let relativePath = try ArtifactRelativePath(segments: [
                ".xcircuite", "runs", "run-1", "planning", "rejected-plan-snapshots", name + ".jsonl",
            ])
            _ = try await store.persistArtifact(
                content: Data(name.utf8),
                logicalID: logicalID,
                relativePath: relativePath,
                descriptor: .init(role: .output, kind: .other, format: .text),
                runID: "run-1",
                producer: nil,
                mode: .immutable
            )
        }
        let generator = XcircuiteCandidatePlanGenerator(
            workspaceStore: store,
            artifactStore: XcircuitePlanningArtifactStore(workspaceStore: store)
        )
        do {
            _ = try await generator.generateCandidatePlan(
                request: .init(runID: "run-1", rejectedPlansArtifactID: logicalID),
                projectRoot: root
            )
            Issue.record("An ambiguous logical ID cannot identify one snapshot.")
        } catch let error as XcircuiteCandidatePlanGenerationError {
            guard case .invalidArtifactReference(_, let reason) = error else { throw error }
            #expect(reason.contains("Ambiguous rejection history"))
        }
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
