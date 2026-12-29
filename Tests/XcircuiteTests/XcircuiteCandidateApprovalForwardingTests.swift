import CircuiteFoundation
import DesignFlowKernel
import Foundation
import Testing
import ToolQualification
@testable import Xcircuite

@Suite("Candidate attestation approval forwarding", .timeLimit(.minutes(1)))
struct XcircuiteCandidateApprovalForwardingTests {
    @Test
    func wrapperPreservesPhysicalReviewRefusal() async throws {
        let root = try makeRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let context = FlowExecutionContext(workspaceID: try FlowWorkspaceID(rawValue: "approval-workspace"),
            runID: "approval-run", infrastructure: store, toolRegistry: ToolRegistry(), healthResults: [:])
        let wrapped = PhysicalDesignReviewFlowStageExecutor(manifestInput: .path("manifest.json"))
        let executor = try XcircuiteCandidateAttestingFlowStageExecutor(wrapped: wrapped, producer: producer())
        let approval = try approval(runID: context.runID, stageID: wrapped.stageID, rootID: store.artifactRootID)
        let reviewed = FlowStageResult(stageID: wrapped.stageID, status: .succeeded)
        let diagnostics = try await executor.validateApproval(approval, reviewedResult: reviewed, context: context)
        let expected = try await wrapped.validateApproval(approval, reviewedResult: reviewed, context: context)
        #expect(diagnostics == expected)
        #expect(diagnostics.map(\.code) == ["PHYSICAL_DESIGN_REVIEW_PACKET_MISSING"])
        #expect(diagnostics.first?.severity == .error)
        #expect(diagnostics.first?.message
            == "The approved stage result does not contain an immutable physical-design review packet.")
    }

    @Test
    func wrapperForwardsExactArgumentsAndThrownFailure() async throws {
        let root = try makeRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let wrapped = ApprovalValidator()
        let executor = try XcircuiteCandidateAttestingFlowStageExecutor(wrapped: wrapped, producer: producer())
        let approval = try approval(runID: "approval-run", stageID: wrapped.stageID, rootID: store.artifactRootID)
        let reviewed = FlowStageResult(stageID: wrapped.stageID, status: .blocked, diagnostics: [
            FlowDiagnostic(severity: .warning, code: "REVIEW", message: "Exact reviewed result")
        ])
        let context = FlowExecutionContext(workspaceID: try FlowWorkspaceID(rawValue: "approval-workspace"),
            runID: approval.runID, infrastructure: store, toolRegistry: ToolRegistry(), healthResults: [:],
            stageInputArtifacts: [approval.evidence.plan])
        await #expect(throws: ApprovalFailure.refused) {
            try await executor.validateApproval(approval, reviewedResult: reviewed, context: context)
        }
        #expect(await wrapped.receivedApproval == approval)
        #expect(await wrapped.receivedResult == reviewed)
        #expect(await wrapped.receivedRunID == context.runID)
        #expect(await wrapped.receivedWorkspaceID == context.workspaceID)
        #expect(await wrapped.receivedInputs == context.stageInputArtifacts)
    }

    @Test
    func ordinaryExecutorKeepsTheGenericApprovalGate() async throws {
        let root = try makeRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let wrapped = OrdinaryExecutor()
        let executor = try XcircuiteCandidateAttestingFlowStageExecutor(wrapped: wrapped, producer: producer())
        let approval = try approval(runID: "approval-run", stageID: wrapped.stageID, rootID: store.artifactRootID)
        let context = FlowExecutionContext(workspaceID: try FlowWorkspaceID(rawValue: "approval-workspace"),
            runID: approval.runID, infrastructure: store, toolRegistry: ToolRegistry(), healthResults: [:])
        #expect(try await executor.validateApproval(approval,
            reviewedResult: FlowStageResult(stageID: wrapped.stageID, status: .succeeded), context: context).isEmpty)
    }

    private func approval(runID: String, stageID: String, rootID: ArtifactRootID) throws -> FlowApprovalRecord {
        let reference = try ArtifactReference(digest: ContentDigest(algorithm: .sha256,
            hexadecimalValue: String(repeating: "0", count: 64)), byteCount: 0,
            descriptor: ArtifactDescriptor(role: .input, kind: .other, format: .json))
        let binding = try FlowArtifactBinding(logicalID: "run-plan", reference: reference,
            availability: .local(artifactID: reference.id, rootID: rootID,
                relativePath: ArtifactRelativePath(segments: [".xcircuite", "runs", runID, "plan.json"])))
        return FlowApprovalRecord(runID: runID, stageID: stageID, verdict: .approved,
            reviewer: "reviewer", reviewerKind: .human, evidence: FlowApprovalEvidenceBinding(plan: binding, stageResult: binding))
    }

    private func producer() throws -> ProducerIdentity {
        try ProducerIdentity(kind: .library, identifier: "approval-test", version: "1")
    }

    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func remove(_ root: URL) {
        do { try FileManager.default.removeItem(at: root) }
        catch { Issue.record("Temporary workspace cleanup failed: \(error)") }
    }
}

private enum ApprovalFailure: Error {
    case refused
}

private actor ApprovalValidator: FlowStageExecutor, FlowStageApprovalValidating {
    nonisolated let stageID = "physical.review"
    nonisolated let toolID = "approval-test"
    private(set) var receivedApproval: FlowApprovalRecord?
    private(set) var receivedResult: FlowStageResult?
    private(set) var receivedRunID: String?
    private(set) var receivedWorkspaceID: FlowWorkspaceID?
    private(set) var receivedInputs: [FlowArtifactBinding]?

    func execute(stage: FlowStageDefinition, context: FlowExecutionContext) async throws -> FlowStageResult {
        throw ApprovalFailure.refused
    }

    func validateApproval(_ approval: FlowApprovalRecord, reviewedResult: FlowStageResult,
        context: FlowExecutionContext) async throws -> [FlowDiagnostic] {
        receivedApproval = approval
        receivedResult = reviewedResult
        receivedRunID = context.runID
        receivedWorkspaceID = context.workspaceID
        receivedInputs = context.stageInputArtifacts
        throw ApprovalFailure.refused
    }
}

private struct OrdinaryExecutor: FlowStageExecutor {
    let stageID = "ordinary"
    let toolID = "approval-test"

    func execute(stage: FlowStageDefinition, context: FlowExecutionContext) async throws -> FlowStageResult {
        throw ApprovalFailure.refused
    }
}
