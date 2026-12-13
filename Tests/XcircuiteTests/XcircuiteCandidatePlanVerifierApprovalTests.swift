import Foundation
import CircuiteFoundation
import LayoutAutoGen
import LayoutCore
import LayoutIO
import LayoutTech
import PEXEngine
import Testing
import Xcircuite
import XcircuiteFlowCLISupport
import DesignFlowKernel

extension XcircuiteCandidatePlanVerifierTests {
    @Test func missingInputReferenceBlocksPlanVerification() async throws {
        let root = try makeTemporaryRoot("candidate-plan-missing-input")
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let artifactStore = XcircuitePlanningArtifactStore(workspaceStore: store)
        var problem = makeDRCPlanningProblem()
        problem.initialStateRefs = []
        let plan = try XcircuiteCandidatePlanGenerator(
            workspaceStore: store,
            artifactStore: artifactStore
        ).makeCandidatePlan(
            problem: problem,
            problemPath: ".xcircuite/runs/run-1/planning/problem.json"
        )
        let candidatePlanArtifact = try fixtureArtifactBinding(
            artifactID: XcircuitePlanningArtifactStore.candidatePlanArtifactID,
            path: ".xcircuite/runs/run-1/planning/candidate-plan.json",
            kind: .other,
            format: .json,
            sha256: String(repeating: "a", count: 64),
            byteCount: 12,
            role: .output
        )

        let verification = await XcircuiteCandidatePlanVerifier(
            workspaceStore: store,
            artifactStore: artifactStore
        ).makePlanVerification(
            plan: plan,
            candidatePlanArtifact: candidatePlanArtifact
        )

        #expect(verification.candidatePlanRef == candidatePlanArtifact.reference)
        #expect(verification.artifactBindings == [candidatePlanArtifact])
        #expect(
            try candidatePlanArtifact.requireLocalRelativePath().stringValue
                == ".xcircuite/runs/run-1/planning/candidate-plan.json"
        )
        #expect(verification.accepted == false)
        #expect(verification.stepResults.first?.status == "blocked")
        #expect(verification.diagnostics.contains { $0.code == "missing-input-refs" })
        #expect(verification.nextActions.contains("provide-input-ref:layout-ref"))
    }

    @Test func lvsPolicyRepairPlanBlocksAcceptanceOnApprovalGate() async throws {
        let root = try makeTemporaryRoot("candidate-plan-lvs-approval-gate")
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let artifactStore = XcircuitePlanningArtifactStore(workspaceStore: store)
        let plan = try XcircuiteCandidatePlanGenerator(
            workspaceStore: store,
            artifactStore: artifactStore
        ).makeCandidatePlan(
            problem: makeLVSPlanningProblem(),
            problemPath: ".xcircuite/runs/run-2/planning/problem.json"
        )
        let candidatePlanArtifact = try fixtureArtifactBinding(
            artifactID: XcircuitePlanningArtifactStore.candidatePlanArtifactID,
            path: ".xcircuite/runs/run-2/planning/candidate-plan.json",
            kind: .other,
            format: .json,
            sha256: String(repeating: "a", count: 64),
            byteCount: 12,
            role: .output
        )

        let verification = await XcircuiteCandidatePlanVerifier(
            workspaceStore: store,
            artifactStore: artifactStore
        ).makePlanVerification(
            plan: plan,
            candidatePlanArtifact: candidatePlanArtifact
        )

        #expect(verification.accepted == false)
        #expect(verification.stepResults.first?.status == "preflight-passed")
        #expect(verification.gateResults.contains { $0.gateID == "approval-gate" && $0.status == "blocked" })
        #expect(verification.nextActions.contains("request-human-approval:approval-gate"))
        #expect(verification.nextActions.contains("run-verification-gate:native-lvs"))
    }

    @Test func riskRequiredApprovalAddsReviewAndSyntheticApprovalGate() async throws {
        let root = try makeTemporaryRoot("candidate-plan-risk-approval-gate")
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let artifactStore = XcircuitePlanningArtifactStore(workspaceStore: store)
        var plan = makeSingleStepPlan(
            runID: "run-risk",
            domainID: "layout-edit",
            operationID: "layout.add-rect",
            maturity: "implemented"
        )
        plan.riskClassifications = [
            XcircuitePlanningRiskClassification(
                riskID: "policy-mutation-risk",
                category: "lvs-policy",
                severity: "high",
                scope: "candidate-plan",
                description: "Policy mutation requires explicit review before execution.",
                affectedObjectiveIDs: ["objective-1"],
                affectedActionIDs: ["candidate-action-1"],
                requiredApprovals: ["policy-repair-approval"],
                mitigationActions: ["approval-gate", "native-lvs"]
            ),
        ]

        let candidatePlanArtifact = try fixtureArtifactBinding(
            artifactID: XcircuitePlanningArtifactStore.candidatePlanArtifactID,
            path: ".xcircuite/runs/run-risk/planning/candidate-plan.json",
            kind: .other,
            format: .json,
            sha256: String(repeating: "a", count: 64),
            byteCount: 12,
            role: .output
        )
        let verification = await XcircuiteCandidatePlanVerifier(
            workspaceStore: store,
            artifactStore: artifactStore
        ).makePlanVerification(
            plan: plan,
            candidatePlanArtifact: candidatePlanArtifact
        )

        #expect(verification.accepted == false)
        #expect(verification.riskReviews.map(\.riskID) == ["policy-mutation-risk"])
        #expect(verification.riskReviews.first?.status == "approval-required")
        #expect(verification.riskReviews.first?.approvalReviews.map(\.status) == ["missing"])
        #expect(verification.riskReviews.first?.affectedStepIDs == ["run-risk-candidate-plan-1-step-1"])
        #expect(verification.gateResults.contains {
            $0.gateID == "approval-gate" && $0.status == "blocked"
        })
        #expect(verification.diagnostics.contains { $0.code == "risk-approval-required" })
        #expect(verification.nextActions.contains("request-human-approval:policy-repair-approval"))
    }

    @Test func recordedRiskApprovalPassesSyntheticApprovalGate() async throws {
        let root = try makeTemporaryRoot("candidate-plan-approved-risk-integrity")
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let artifactStore = XcircuitePlanningArtifactStore(workspaceStore: store)
        try await store.ensureWorkspace()
        try await prepareTestRun(runID: "run-risk-approved", store: store)
        var plan = makeSingleStepPlan(
            runID: "run-risk-approved",
            domainID: "layout-edit",
            operationID: "layout.add-rect",
            maturity: "implemented"
        )
        plan.riskClassifications = [
            XcircuitePlanningRiskClassification(
                riskID: "policy-mutation-risk",
                category: "lvs-policy",
                severity: "high",
                scope: "candidate-plan",
                description: "Policy mutation requires explicit review before execution.",
                affectedObjectiveIDs: ["objective-1"],
                affectedActionIDs: ["candidate-action-1"],
                requiredApprovals: ["policy-repair-approval"],
                mitigationActions: ["approval-gate", "native-lvs"]
            ),
        ]
        let candidatePlanArtifact = try await artifactStore.persistCandidatePlan(
            plan,
            runID: "run-risk-approved",
            projectRoot: root
        )
        let reviewEvidencePath = try ArtifactRelativePath(
            segments: [
                ".xcircuite",
                "runs",
                "run-risk-approved",
                "review",
                "policy-repair-review.json",
            ]
        )
        let reviewEvidenceArtifact = try await store.persistProjectArtifact(
            content: Data("{}".utf8),
            logicalID: "policy-repair-review-evidence",
            relativePath: reviewEvidencePath,
            descriptor: ArtifactDescriptor(role: .output, kind: .report, format: .json),
            mode: .immutable
        )
        let approval = FlowApprovalRecord(
            runID: "run-risk-approved",
            stageID: "policy-repair-approval",
            verdict: .approved,
            reviewer: "reviewer-1",
            note: "Approved for policy repair regression.",
            evidence: FlowApprovalEvidenceBinding(
                plan: candidatePlanArtifact,
                stageResult: reviewEvidenceArtifact
            )
        )

        let verification = await XcircuiteCandidatePlanVerifier(
            workspaceStore: store,
            artifactStore: artifactStore
        ).makePlanVerification(
            plan: plan,
            candidatePlanArtifact: candidatePlanArtifact,
            approvals: [approval],
            projectRoot: root
        )

        #expect(approval.evidence.plan == candidatePlanArtifact)
        #expect(approval.evidence.stageResult == reviewEvidenceArtifact)
        #expect(approval.evidence.plan.reference != approval.evidence.stageResult.reference)
        #expect(try candidatePlanArtifact.requireLocalRootID() == store.artifactRootID)
        #expect(try reviewEvidenceArtifact.requireLocalRelativePath() == reviewEvidencePath)
        #expect(verification.accepted)
        #expect(verification.riskReviews.first?.status == "approved")
        #expect(verification.riskReviews.first?.approvalReviews.map { $0.status } == ["approved"])
        #expect(verification.gateResults.contains {
            $0.gateID == "approval-gate" && $0.status == "passed"
        })
        #expect(verification.diagnostics.contains { $0.code == "risk-approval-required" } == false)
        #expect(verification.nextActions.contains("request-human-approval:policy-repair-approval") == false)
    }

    @Test func retainedApprovalWithAlternateEvidenceBindingDoesNotUnlockRiskGate() async throws {
        let root = try makeTemporaryRoot("candidate-plan-approval-alternate-binding")
        defer { removeTemporaryRoot(root) }
        let runID = "run-approval-alternate-binding"
        let approvalID = "policy-repair-approval"
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let registry = try XcircuiteOperationRegistryTests.layoutMutationRegistry()
        let artifactStore = XcircuitePlanningArtifactStore(
            workspaceStore: store,
            snapshotBuilder: XcircuiteActionDomainSnapshotBuilder(operationRegistry: registry)
        )
        try await store.ensureWorkspace()
        try await prepareTestRun(runID: runID, store: store)
        _ = try await artifactStore.persistActionDomainSnapshot(runID: runID, projectRoot: root)
        var plan = makeSingleStepPlan(
            runID: runID,
            domainID: "layout-edit",
            operationID: "layout.add-rect",
            maturity: .availableUnqualified
        )
        plan.steps[0].requiredInputRefs = ["document-ref", "cell-ref", "layer-ref"]
        plan.steps[0].parameterHints = [
            "satisfiedPreconditions": .textList(["cell-exists", "unique-shape-id", "positive-rect-size"]),
        ]
        plan.riskClassifications = [
            XcircuitePlanningRiskClassification(
                riskID: "policy-mutation-risk",
                category: "lvs-policy",
                severity: "high",
                scope: "candidate-plan",
                description: "Policy mutation requires explicit review before execution.",
                affectedObjectiveIDs: [],
                affectedActionIDs: ["candidate-action-1"],
                requiredApprovals: [approvalID],
                mitigationActions: ["approval-gate"]
            ),
        ]
        _ = try await artifactStore.persistPlanningProblem(
            makeRetainedPlanningProblem(for: plan),
            runID: runID,
            projectRoot: root
        )
        let candidatePlanArtifact = try await artifactStore.persistCandidatePlan(
            plan,
            runID: runID,
            projectRoot: root
        )
        let initialVerification = try await XcircuiteCandidatePlanVerifier(
            workspaceStore: store,
            artifactStore: artifactStore
        ).verifyCandidatePlan(
            request: XcircuiteCandidatePlanVerificationRequest(runID: runID),
            projectRoot: root
        )
        #expect(initialVerification.accepted == false)

        let approval = FlowApprovalRecord(
            runID: runID,
            stageID: approvalID,
            verdict: .approved,
            reviewer: "reviewer-1",
            note: "This fixture intentionally reverses the evidence binding.",
            createdAt: Date(timeIntervalSince1970: 1_700_000_001),
            evidence: FlowApprovalEvidenceBinding(
                plan: initialVerification.planVerificationArtifact,
                stageResult: candidatePlanArtifact
            )
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let approvalContent = try encoder.encode(approval)
        let approvalRelativePath = try ArtifactRelativePath(
            segments: [".xcircuite", "runs", runID, "approvals", "\(approvalID).json"]
        )
        let approvalArtifact = try await store.persistProjectArtifact(
            content: approvalContent,
            logicalID: "approval-\(approvalID)",
            relativePath: approvalRelativePath,
            descriptor: ArtifactDescriptor(role: .output, kind: .report, format: .json),
            mode: .immutable
        )
        let action = FlowRunActionRecord(
            actionID: "\(runID)-alternate-binding-approval",
            runID: runID,
            stageID: approvalID,
            actor: FlowRunActor(kind: .human, identifier: "reviewer-1"),
            actionKind: "planning.approve-candidate-plan-risk",
            status: .succeeded,
            inputs: [
                initialVerification.planVerificationArtifact.reference,
                candidatePlanArtifact.reference,
            ],
            outputs: [approvalArtifact.reference],
            createdAt: approval.createdAt
        )
        #expect(try approvalArtifact.requireLocalRootID() == store.artifactRootID)
        #expect(try approvalArtifact.requireLocalRelativePath() == approvalRelativePath)
        _ = try await store.appendApprovalArtifact(
            content: approvalContent,
            logicalID: approvalArtifact.logicalID,
            relativePath: approvalRelativePath,
            descriptor: approvalArtifact.descriptor,
            producer: approvalArtifact.producer,
            approval: approval,
            action: action
        )

        do {
            _ = try await XcircuiteCandidatePlanVerifier(
                workspaceStore: store,
                artifactStore: artifactStore
            ).verifyCandidatePlan(
                request: XcircuiteCandidatePlanVerificationRequest(runID: runID),
                projectRoot: root
            )
            Issue.record("Alternate approval evidence binding must not unlock the risk gate.")
        } catch let error as XcircuiteCandidatePlanVerificationError {
            guard case .stalePlanVerification = error else {
                Issue.record("Expected stalePlanVerification, got \(error).")
                return
            }
        }
    }

}
