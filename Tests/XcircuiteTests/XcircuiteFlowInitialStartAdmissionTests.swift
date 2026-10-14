import CircuiteFoundation
import DesignFlowKernel
import Foundation
import Testing
@testable import Xcircuite

@Suite("Xcircuite atomic initial-start admission", .timeLimit(.minutes(1)))
struct XcircuiteFlowInitialStartAdmissionTests {
    @Test
    func independentStoresStartOnePreparedCandidateAndPreserveItsEvidence() async throws {
        let root = try makeRoot()
        defer { remove(root) }
        let first = try XcircuiteWorkspaceStore(projectRoot: root)
        let second = try XcircuiteWorkspaceStore(projectRoot: root)
        let current = try await makePreparedRun(store: first)
        let plan = FlowRunPlan(runID: current.runID, intent: "Verify the prepared candidate", stages: [
            FlowStageDefinition(stageID: "verify", displayName: "Verify")
        ])
        let firstCoordinator = FlowRunLedgerCoordinator(persistence: first)
        let secondCoordinator = FlowRunLedgerCoordinator(persistence: second)
        async let firstResult = capture {
            try await firstCoordinator.admitInitialStart(current, plan: plan)
        }
        async let secondResult = capture {
            try await secondCoordinator.admitInitialStart(current, plan: plan)
        }
        var winners: [FlowRunLedger] = []
        var conflicts = 0
        for result in try await [firstResult, secondResult] {
            switch result {
            case .success(let ledger): winners.append(ledger)
            case .failure(let error):
                #expect(error == .concurrentUpdate(runID: current.runID,
                    expectedRevision: current.runManifest.revision,
                    actualRevision: current.runManifest.revision + 1))
                conflicts += 1
            }
        }
        #expect(winners.count == 1)
        #expect(conflicts == 1)
        let winner = try #require(winners.first)
        #expect(winner.runManifest.status == .running)
        #expect(winner.runManifest.revision == current.runManifest.revision + 1)
        #expect(winner.runManifest.startedAt == winner.runManifest.updatedAt)
        #expect(winner.plan == plan)
        #expect(winner.artifacts == current.artifacts)
        #expect(winner.actions == current.actions)
        #expect(winner.stages == current.stages)
        #expect(try await first.loadAttestedRunLedger(runID: current.runID) == winner)
        #expect(try await second.loadAttestedRunLedger(runID: current.runID) == winner)
    }

    @Test(arguments: ["plan", "run-plan"])
    func admissionRefusesAnAlreadyBoundPlanWithoutMutation(binding: String) async throws {
        let root = try makeRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        var current = try await makePreparedRun(store: store)
        let plan = FlowRunPlan(runID: current.runID, intent: "Verify", stages: [])
        if binding == "plan" {
            current.plan = plan
            current.runManifest = try manifest(for: current, status: .created)
            current = try await store.saveRunLedger(current)
        } else {
            _ = try await store.persistRunControlArtifact(content: JSONEncoder().encode(plan),
                logicalID: "run-plan",
                relativePath: ArtifactRelativePath(segments: [".xcircuite", "runs", current.runID, "plan.json"]),
                descriptor: .init(role: .input, kind: .other, format: .json),
                runID: current.runID, mode: .immutable)
            current = try await store.loadAttestedRunLedger(runID: current.runID)
        }
        let proposal = try runningProposal(current, plan: plan)
        await #expect(throws: FlowRunLedgerPersistenceError.protectedProjectionMutation(
            runID: current.runID, field: "plan")) {
            try await store.admitRunInitialStart(proposal, expectedRevision: current.runManifest.revision)
        }
        #expect(try await store.loadAttestedRunLedger(runID: current.runID) == current)
    }

    @Test(arguments: ["retained-bytes", "decision-projection", "proposal-artifacts", "proposal-actions"])
    func admissionRejectsChangedCandidateEvidenceWithoutRepairingIt(change: String) async throws {
        let root = try makeRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let current = try await makePreparedRun(store: store)
        let plan = FlowRunPlan(runID: current.runID, intent: "Verify", stages: [])
        var proposal = try runningProposal(current, plan: plan)
        switch change {
        case "retained-bytes":
            let binding = try #require(current.artifacts.first { $0.logicalID == "prepared-candidate-evidence" })
            try Data("tampered".utf8).write(to: root.appending(path: binding.path), options: .atomic)
        case "decision-projection":
            try Data("tampered".utf8).write(
                to: root.appending(path: ".xcircuite/runs/\(current.runID)/actions.jsonl"), options: .atomic)
        case "proposal-artifacts":
            proposal.artifacts.removeAll()
        default:
            proposal.actions.removeAll()
        }
        do {
            _ = try await store.admitRunInitialStart(proposal, expectedRevision: current.runManifest.revision)
            Issue.record("Changed retained evidence must refuse first-execution ownership.")
        } catch let error as FlowRunLedgerPersistenceError {
            switch change {
            case "retained-bytes", "decision-projection":
                guard case .artifactIntegrityFailure = error else {
                    Issue.record("Unexpected evidence refusal: \(error)")
                    return
                }
            default:
                #expect(error == .protectedProjectionMutation(runID: current.runID, field: "initial-start"))
            }
        }
        #expect(try await store.loadRunLedger(runID: current.runID) == current)
        if change == "decision-projection" {
            #expect(try Data(contentsOf: root.appending(path:
                ".xcircuite/runs/\(current.runID)/actions.jsonl")) == Data("tampered".utf8))
        }
    }

    private func makePreparedRun(store: XcircuiteWorkspaceStore) async throws -> FlowRunLedger {
        let runID = "initial-start-candidate"
        try await prepareTestRun(runID: runID, store: store)
        let binding = try await store.persistArtifact(content: Data("prepared candidate evidence".utf8),
            logicalID: "prepared-candidate-evidence",
            relativePath: ArtifactRelativePath(segments: [".xcircuite", "runs", runID, "candidate-evidence.json"]),
            descriptor: .init(role: .output, kind: .evidence, format: .json),
            runID: runID, producer: nil, mode: .immutable)
        try await store.appendRunAction(FlowRunActionRecord(actionID: "prepared-candidate-action", runID: runID,
            actor: .init(kind: .agent, identifier: "candidate-storage-test"),
            actionKind: "planning.prepareCandidateEvidence", status: .succeeded, outputs: [binding.reference]))
        return try await store.loadAttestedRunLedger(runID: runID)
    }

    private func runningProposal(_ current: FlowRunLedger, plan: FlowRunPlan) throws -> FlowRunLedger {
        var proposal = current
        proposal.plan = plan
        proposal.runManifest = try manifest(for: current, status: .running)
        return proposal
    }

    private func manifest(for current: FlowRunLedger, status: FlowRunStatus) throws -> FlowRunManifest {
        let timestamp = current.runManifest.updatedAt.addingTimeInterval(1)
        return try FlowRunManifest(runID: current.runID, status: status,
            revision: current.runManifest.revision + 1, actor: current.runManifest.actor,
            intent: current.runManifest.intent, parentRunID: current.runManifest.parentRunID,
            createdAt: current.runManifest.createdAt, updatedAt: timestamp,
            startedAt: status == .running ? timestamp : current.runManifest.startedAt,
            finishedAt: nil, artifacts: current.artifacts)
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
