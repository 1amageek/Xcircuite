import DesignFlowKernel
import CircuiteFoundation
import Foundation
import LogicIR
import PDKCore
import PhysicalDesignCore
import Testing
import ToolQualification
@testable import Xcircuite

@Suite("Physical design flow stage adapter")
struct PhysicalDesignFlowStageExecutorTests {
    @Test("floorplan adapter executes a native request and verifies immutable artifacts")
    func floorplanAdapterExecutes() async throws {
        let root = try makeRoot(name: "physical-design-adapter")
        defer { removeRoot(root) }
        let runID = "physical-design-adapter"
        let request = try makeRequest(
            root: root,
            runID: runID,
            topDesignName: "adapter_top",
            stage: .floorplan,
            snapshot: PhysicalDesignSnapshot(
                topCell: "adapter_top",
                cells: [PhysicalDesignSnapshot.Cell(id: "U1", master: "BUF_X1")]
            )
        )
        let requestURL = root.appending(path: "request.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        try encoder.encode(request).write(to: requestURL, options: [.atomic])
        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: root)
        try await workspaceStore.createWorkspace()
        _ = try await prepareTestRun(runID: runID, store: workspaceStore)
        let manifest = try await workspaceStore.loadManifest()
        let context = FlowExecutionContext(
            workspaceID: try FlowWorkspaceID(rawValue: manifest.identity.projectID),
            runID: runID,
            infrastructure: workspaceStore,
            toolRegistry: ToolRegistry(),
            healthResults: [:]
        )

        let result = try await PhysicalDesignFlowStageExecutor.local(
            stageID: "physical.floorplan",
            requestInput: .path(requestURL.path)
        ).execute(
            stage: FlowStageDefinition(stageID: "physical.floorplan", displayName: "Floorplan"),
            context: context
        )

        #expect(result.status == .succeeded)
        #expect(result.artifacts.count == 6)
        #expect(result.artifacts.contains { $0.artifactID == "physical.floorplan-request" })
        #expect(result.artifacts.contains { $0.artifactID == "physical.floorplan-domain-result" })
        #expect(result.gates.contains { $0.gateID == "artifact-integrity" && $0.status == .passed })
        await expectVerified(result.artifacts, using: context.infrastructure)
    }

    @Test("adapter blocks a request sent to the wrong physical stage")
    func stageMismatchIsBlocked() async throws {
        let root = try makeRoot(name: "physical-design-stage-mismatch")
        defer { removeRoot(root) }
        let runID = "physical-design-stage-mismatch"
        let request = try makeRequest(
            root: root,
            runID: runID,
            topDesignName: "adapter_top",
            stage: .placement,
            snapshot: PhysicalDesignSnapshot(topCell: "adapter_top")
        )
        let requestURL = root.appending(path: "request.json")
        try JSONEncoder().encode(request).write(to: requestURL, options: [.atomic])
        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: root)
        try await workspaceStore.createWorkspace()
        _ = try await prepareTestRun(runID: runID, store: workspaceStore)
        let manifest = try await workspaceStore.loadManifest()
        let context = FlowExecutionContext(
            workspaceID: try FlowWorkspaceID(rawValue: manifest.identity.projectID),
            runID: runID,
            infrastructure: workspaceStore,
            toolRegistry: ToolRegistry(),
            healthResults: [:]
        )

        let result = try await PhysicalDesignFlowStageExecutor.local(
            stageID: "physical.floorplan",
            requestInput: .path(requestURL.path)
        ).execute(
            stage: FlowStageDefinition(stageID: "physical.floorplan", displayName: "Floorplan"),
            context: context
        )

        #expect(result.status == .blocked)
        #expect(result.diagnostics.contains { $0.code == "PHYSICAL_DESIGN_STAGE_MISMATCH" })
    }

    @Test("physical review persists a packet and resumes through the flow approval gate")
    func physicalReviewApprovalResumesFlow() async throws {
        let root = try makeRoot(name: "physical-design-review-resume")
        defer { removeRoot(root) }
        let runID = "physical-design-review-resume"
        let request = try makeRequest(
            root: root,
            runID: runID,
            topDesignName: "review_top",
            stage: .floorplan,
            snapshot: PhysicalDesignSnapshot(
                topCell: "review_top",
                cells: [PhysicalDesignSnapshot.Cell(id: "U1", master: "BUF_X1")]
            )
        )
        let requestURL = root.appending(path: "request.json")
        try JSONEncoder().encode(request).write(to: requestURL, options: [.atomic])
        let manifestPath = "runs/\(runID)/physical-design/floorplan/run-manifest.json"
        let executors: [any FlowStageExecutor] = [
            PhysicalDesignFlowStageExecutor.local(
                stageID: "physical.floorplan",
                requestInput: .path(requestURL.path)
            ),
            PhysicalDesignReviewFlowStageExecutor(
                manifestInput: .path(manifestPath)
            )
        ]
        let stages = [
            FlowStageDefinition(stageID: "physical.floorplan", displayName: "Floorplan"),
            FlowStageDefinition(
                stageID: "physical.review",
                displayName: "Physical Design Review",
                requiresApproval: true
            )
        ]
        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: root)
        try await workspaceStore.createWorkspace()
        let manifest = try await workspaceStore.loadManifest()
        let workspaceID = try FlowWorkspaceID(rawValue: manifest.identity.projectID)
        let operation = FlowOperationRequest(
            workspaceID: workspaceID,
            runID: runID,
            intent: "Run physical design and obtain human review.",
            stages: stages
        )
        let orchestrator = DefaultFlowOrchestrator(
            infrastructure: workspaceStore,
            ledgerPersistence: workspaceStore,
            producer: try ProducerIdentity(
                kind: .library,
                identifier: "XcircuiteTests",
                version: "1.0.0"
            ),
            progressStore: FlowRunProgressStore(persistence: workspaceStore)
        )
        let reviewBundler = DefaultFlowRunReviewBundler(
            loader: workspaceStore,
            persistence: workspaceStore
        )
        let ledgerInspector = DefaultFlowRunLedgerInspector(reviewBundler: reviewBundler)
        let initial = try await orchestrator.run(
            request: operation,
            toolRegistry: ToolRegistry(),
            healthResults: [:],
            executors: executors
        )
        #expect(
            initial.status == .blocked,
            "Unexpected physical review run result: \(initial.stages)"
        )
        #expect(initial.stages.last?.artifacts.contains { $0.artifactID == "physical-design-review-packet" } == true)
        #expect(initial.stages.last?.gates.contains { $0.gateID == "approval" && $0.status == .incomplete } == true)

        _ = try await DefaultFlowGateApprovalRecorder(
            loader: workspaceStore,
            inspector: ledgerInspector,
            approvalPersistence: workspaceStore,
            artifactLocationValidator: DefaultFlowRunArtifactLocationValidator(storagePrefix: ".xcircuite")
        ).recordApproval(
            FlowGateApprovalRequest(
                workspaceID: workspaceID,
                runID: runID,
                stageID: "physical.review",
                verdict: .approved,
                reviewer: "human-reviewer",
                note: "Reviewed immutable layout revision and design diff."
            )
        )
        let resumed = try await DefaultFlowRunResumer(
            loader: workspaceStore,
            orchestrator: orchestrator,
            inspector: ledgerInspector,
            artifactPersistence: workspaceStore,
            artifactLocationValidator: DefaultFlowRunArtifactLocationValidator(storagePrefix: ".xcircuite")
        ).resumeRun(
            request: FlowRunResumeRequest(workspaceID: workspaceID, runID: runID),
            toolRegistry: ToolRegistry(),
            healthResults: [:],
            executors: executors
        )
        #expect(resumed.result.status == .succeeded)
        #expect(resumed.result.stages.last?.gates.contains { $0.gateID == "approval" && $0.status == .passed } == true)
        #expect(resumed.summary.approvalCount == 1)
    }

    private func makeRequest(
        root: URL,
        runID: String,
        topDesignName: String,
        stage: PhysicalDesignStage,
        snapshot: PhysicalDesignSnapshot
    ) throws -> PhysicalDesignRequest {
        let design = try writeFixture(
            Data("{\"topDesignName\":\"\(topDesignName)\"}".utf8),
            path: "inputs/design.json",
            artifactID: "physical-design-logic-input",
            kind: .netlist,
            format: .json,
            root: root
        )
        let constraints = try writeFixture(
            Data("create_clock -name func".utf8),
            path: "inputs/constraints.sdc",
            artifactID: "physical-design-constraints-input",
            kind: .constraint,
            format: .sdc,
            root: root
        )
        let pdk = try writeFixture(
            Data("{\"processID\":\"fixture-130nm\",\"version\":\"1\"}".utf8),
            path: "inputs/pdk.json",
            artifactID: "physical-design-pdk-input",
            kind: .technology,
            format: .json,
            root: root
        )
        let designBinding = try PhysicalDesignArtifactBinding(flowBinding: design)
        let constraintsBinding = try PhysicalDesignArtifactBinding(flowBinding: constraints)
        let pdkBinding = try PhysicalDesignArtifactBinding(flowBinding: pdk)
        return PhysicalDesignRequest(
            runID: runID,
            inputBindings: [designBinding, constraintsBinding, pdkBinding],
            design: LogicDesignReference(
                artifact: design.reference,
                topDesignName: topDesignName,
                designDigest: design.digest.hexadecimalValue
            ),
            constraints: constraintsBinding,
            requestedModeIDs: ["func"],
            pdk: PDKReference(
                manifest: pdk.reference,
                manifestLocator: try pdk.localLocator(),
                processID: "fixture-130nm",
                version: "1",
                digest: pdk.digest.hexadecimalValue
            ),
            stage: stage,
            initialSnapshot: snapshot
        )
    }

    private func writeFixture(
        _ data: Data,
        path: String,
        artifactID: String,
        kind: ArtifactKind,
        format: ArtifactFormat,
        root: URL
    ) throws -> FlowArtifactBinding {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
        return try StageArtifactReferenceBuilder().reference(
            for: url,
            projectRoot: root,
            artifactID: artifactID,
            role: .input,
            kind: kind,
            format: format
        )
    }

    private func expectVerified(
        _ artifacts: [FlowArtifactBinding],
        using infrastructure: any FlowRunInfrastructure
    ) async {
        for artifact in artifacts {
            let integrity = await infrastructure.verifyArtifact(artifact)
            #expect(
                integrity.isVerified,
                "Expected exact artifact verification for \(artifact.logicalID); issues: \(integrity.issues)"
            )
        }
    }

    private func makeRoot(name: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func removeRoot(_ root: URL) {
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record("Failed to remove temporary root: \(error)")
        }
    }

}
