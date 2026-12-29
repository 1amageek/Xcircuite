import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation
import Testing
import ToolQualification
@testable import Xcircuite

@Suite("Xcircuite rejected approval revision", .timeLimit(.minutes(1)))
struct XcircuiteRejectedApprovalRevisionTests {
    @Test(arguments: [false, true])
    func independentStoresReviseOneRejectionAndRetainBothDecisions(projectRejection: Bool) async throws {
        let root = try makeRoot()
        defer { remove(root) }
        let first = try XcircuiteWorkspaceStore(projectRoot: root)
        let second = try XcircuiteWorkspaceStore(projectRoot: root)
        let original = try await rejectedRun(store: first, projectRejection: projectRejection)
        let previous = try #require(original.approvals.first)
        let payload = try revision(previous, verdict: projectRejection ? .waived : .approved)
        async let firstResult = capture { try await apply(payload, previous: previous, current: original, store: first) }
        async let secondResult = capture { try await apply(payload, previous: previous, current: original, store: second) }
        var winners: [FlowRunLedger] = []
        var conflicts = 0
        for result in try await [firstResult, secondResult] {
            switch result {
            case .success(let ledger): winners.append(ledger)
            case .failure(let error):
                #expect(error == .concurrentUpdate(runID: original.runID,
                    expectedRevision: original.runManifest.revision,
                    actualRevision: original.runManifest.revision + 1))
                conflicts += 1
            }
        }
        #expect(winners.count == 1)
        #expect(conflicts == 1)
        let winner = try #require(winners.first)
        #expect(winner.approvals == [payload.approval])
        #expect(winner.actions.starts(with: original.actions))
        #expect(winner.actions.last == payload.action)
        #expect(winner.stages == original.stages)
        #expect(winner.plan == original.plan)
        #expect(winner.runManifest.status == original.runManifest.status)
        #expect(winner.runManifest.finishedAt == original.runManifest.finishedAt)
        let previousBinding = try #require(original.artifacts.first { $0.logicalID == "approval-review" })
        let retainedPrevious = try #require(winner.artifacts.first { $0.reference == previousBinding.reference })
        #expect(retainedPrevious.logicalID == previousBinding.logicalID)
        #expect(retainedPrevious.producer == previousBinding.producer)
        #expect(retainedPrevious.path == ".xcircuite/runs/\(original.runID)/approvals/history/review-\(previousBinding.digest.hexadecimalValue).json")
        #expect(try await first.readJSON(FlowApprovalRecord.self, from: retainedPrevious) == previous)
        let revised = try #require(winner.artifacts.first { $0.logicalID == payload.logicalID })
        #expect(try await second.loadArtifactContent(for: revised) == payload.content)
        #expect(try await first.readJSON(FlowApprovalRecord.self,
            from: ".xcircuite/runs/\(original.runID)/approvals/review.json") == payload.approval)
        #expect(winner.artifacts.contains(previous.evidence.stageResult))
        #expect(try await first.loadAttestedRunLedger(runID: original.runID) == winner)
        #expect(try await second.loadAttestedRunLedger(runID: original.runID) == winner)
    }

    @Test(arguments: ["review-bytes", "decision-bytes", "new-history-conflict", "changed-review", "approved-reversal"])
    func invalidRevisionDoesNotModifyOrRepairCurrentEvidence(change: String) async throws {
        let root = try makeRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        var current = try await rejectedRun(store: store)
        var previous = try #require(current.approvals.first)
        var payload = try revision(previous)
        switch change {
        case "review-bytes":
            try Data("tampered".utf8).write(to: root.appending(path: previous.evidence.stageResult.path), options: .atomic)
        case "decision-bytes":
            try Data("tampered".utf8).write(to: root.appending(path:
                ".xcircuite/runs/\(current.runID)/approvals/review.json"), options: .atomic)
        case "new-history-conflict":
            let destination = root.appending(path: payload.path.stringValue)
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("conflict".utf8).write(to: destination, options: .atomic)
        case "changed-review":
            var changed = payload.approval
            changed.evidence.stageResult = previous.evidence.plan
            payload = try revision(previous, replacing: changed)
        default:
            current = try await apply(payload, previous: previous, current: current, store: store)
            previous = payload.approval
            payload = try revision(previous)
        }
        let before = try await store.loadRunLedger(runID: current.runID)
        do {
            _ = try await apply(payload, previous: previous, current: current, store: store)
            Issue.record("An invalid approval revision was admitted.")
        } catch {
            switch change {
            case "review-bytes", "decision-bytes":
                guard let error = error as? FlowRunLedgerPersistenceError,
                      case .artifactIntegrityFailure = error else {
                    Issue.record("Unexpected integrity refusal: \(error)")
                    return
                }
            case "new-history-conflict":
                #expect(error as? XcircuiteWorkspaceStoreError == .immutableArtifactConflict(payload.path.stringValue))
            default:
                #expect(error as? FlowRunLedgerPersistenceError == .protectedProjectionMutation(
                    runID: current.runID, field: "rejected-approval-revision"))
            }
        }
        #expect(try await store.loadRunLedger(runID: current.runID) == before)
        if change == "new-history-conflict" {
            #expect(try Data(contentsOf: root.appending(path: payload.path.stringValue)) == Data("conflict".utf8))
        }
    }

    private struct Revision: Sendable {
        let approval: FlowApprovalRecord
        let content: Data
        let logicalID: String
        let path: ArtifactRelativePath
        let descriptor: ArtifactDescriptor
        let action: FlowRunActionRecord
    }

    private func revision(_ previous: FlowApprovalRecord,
        replacing replacement: FlowApprovalRecord? = nil,
        verdict: FlowApprovalRecord.Verdict = .approved) throws -> Revision {
        var approval = replacement ?? previous
        approval.verdict = verdict
        if verdict == .waived { approval.note = "The unchanged evidence has an explicit accepted waiver." }
        approval.reviewer = "revision-reviewer"
        approval.createdAt = previous.createdAt.addingTimeInterval(1)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let content = try encoder.encode(approval)
        let descriptor = ArtifactDescriptor(role: .output, kind: .report, format: .json)
        let reference = try ArtifactReference(digest: SHA256ContentDigester().digest(data: content),
            byteCount: UInt64(content.count), descriptor: descriptor)
        let logicalID = "approval-\(approval.stageID)-\(reference.digest.hexadecimalValue)"
        let history = "runs/\(approval.runID)/approvals/history/\(approval.stageID)-\(reference.digest.hexadecimalValue).json"
        let path = try ArtifactRelativePath(segments: (".xcircuite/" + history).split(separator: "/").map(String.init))
        let decisionKind: FlowRunReviewDecisionKind = verdict == .waived ? .waiver : .approval
        let action = FlowRunActionRecord(actionID: logicalID, runID: approval.runID, stageID: approval.stageID,
            actor: .init(kind: approval.reviewerKind, identifier: approval.reviewer),
            actionKind: decisionKind.rawValue, status: .succeeded,
            inputs: [approval.evidence.plan.reference, approval.evidence.stageResult.reference], outputs: [reference],
            context: .init(reviewDecision: .init(kind: decisionKind, decision: approval.verdict.rawValue,
                targetID: approval.stageID, targetPath: history, reason: approval.note)), createdAt: approval.createdAt)
        return Revision(approval: approval, content: content, logicalID: logicalID, path: path,
            descriptor: descriptor, action: action)
    }

    private func apply(_ revision: Revision, previous: FlowApprovalRecord, current: FlowRunLedger,
        store: XcircuiteWorkspaceStore) async throws -> FlowRunLedger {
        try await store.reviseRejectedApprovalArtifact(content: revision.content, logicalID: revision.logicalID,
            relativePath: revision.path, descriptor: revision.descriptor, producer: nil,
            approval: revision.approval, action: revision.action, expectedRevision: current.runManifest.revision,
            previousApproval: previous)
    }

    private func rejectedRun(store: XcircuiteWorkspaceStore,
        projectRejection: Bool = false) async throws -> FlowRunLedger {
        let runID = "rejected-approval-revision"
        try await store.createWorkspace()
        let project = try await store.loadManifest()
        let workspaceID = try FlowWorkspaceID(rawValue: project.identity.projectID)
        let orchestrator = try DefaultFlowOrchestrator(infrastructure: store, ledgerPersistence: store,
            producer: ProducerIdentity(kind: .library, identifier: "review-test", version: "1"),
            progressStore: FlowRunProgressStore(persistence: store))
        let request = FlowOperationRequest(workspaceID: workspaceID, runID: runID,
            intent: "Review exact evidence", stages: [
                .init(stageID: "review", displayName: "Review", requiresApproval: true)
            ])
        let initial = try await orchestrator.run(request: request, toolRegistry: ToolRegistry(),
            healthResults: [:], executors: [RevisionReviewExecutor()])
        #expect(initial.status == .blocked)
        let inspector = DefaultFlowRunLedgerInspector(reviewBundler: DefaultFlowRunReviewBundler(
            loader: store, persistence: store))
        let locationValidator = DefaultFlowRunArtifactLocationValidator(storagePrefix: ".xcircuite")
        _ = try await DefaultFlowGateApprovalRecorder(loader: store, inspector: inspector,
            approvalPersistence: store, artifactLocationValidator: locationValidator)
            .recordApproval(.init(workspaceID: workspaceID, runID: runID,
                stageID: "review", verdict: .rejected, reviewer: "original-reviewer", reviewerKind: .human))
        if projectRejection {
            let result = try await DefaultFlowRunResumer(loader: store, orchestrator: orchestrator,
                inspector: inspector, artifactPersistence: store, artifactLocationValidator: locationValidator)
                .resumeRun(request: .init(workspaceID: workspaceID, runID: runID),
                    toolRegistry: ToolRegistry(), healthResults: [:], executors: [RevisionReviewExecutor()])
            #expect(result.result.status == .failed)
        }
        return try await store.loadAttestedRunLedger(runID: runID)
    }

    private func capture(_ operation: @Sendable () async throws -> FlowRunLedger) async throws
        -> Result<FlowRunLedger, FlowRunLedgerPersistenceError> {
        do { return .success(try await operation()) }
        catch let error as FlowRunLedgerPersistenceError { return .failure(error) }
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

private struct RevisionReviewExecutor: FlowStageExecutor {
    let stageID = "review"
    let toolID = "review-test"

    func execute(stage: FlowStageDefinition, context: FlowExecutionContext) async throws -> FlowStageResult {
        FlowStageResult(stageID: stageID, status: .succeeded)
    }
}
