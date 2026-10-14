import CircuiteFoundation
import DesignFlowKernel
import Foundation
import Testing
import ToolQualification
@testable import Xcircuite

@Suite("Xcircuite atomic resume admission", .timeLimit(.minutes(1)))
struct XcircuiteFlowResumeAdmissionTests {
    @Test
    func independentStoresAdmitExactlyOneResume() async throws {
        let root = try makeRoot()
        defer { remove(root) }
        let first = try XcircuiteWorkspaceStore(projectRoot: root)
        let second = try XcircuiteWorkspaceStore(projectRoot: root)
        let snapshot = try await makeFailedRun(store: first)
        let plan = try #require(snapshot.plan)
        let binding = try #require(snapshot.artifacts.first { $0.logicalID == "run-plan" })
        let firstCoordinator = FlowRunLedgerCoordinator(persistence: first)
        let secondCoordinator = FlowRunLedgerCoordinator(persistence: second)

        async let firstResult = capture {
            try await firstCoordinator.admitResume(snapshot, plan: plan, expectedPlan: binding)
        }
        async let secondResult = capture {
            try await secondCoordinator.admitResume(snapshot, plan: plan, expectedPlan: binding)
        }
        var winners: [FlowRunLedger] = []
        var conflicts = 0
        for result in try await [firstResult, secondResult] {
            switch result {
            case .success(let ledger):
                winners.append(ledger)
            case .failure(let error):
                #expect(error == .concurrentUpdate(
                    runID: snapshot.runID,
                    expectedRevision: snapshot.runManifest.revision,
                    actualRevision: snapshot.runManifest.revision + 1
                ))
                conflicts += 1
            }
        }
        #expect(winners.count == 1)
        #expect(conflicts == 1)
        let winner = try #require(winners.first)
        #expect(winner.runManifest.status == .running)
        #expect(winner.runManifest.revision == snapshot.runManifest.revision + 1)
        #expect(winner.runManifest.finishedAt == nil)
        #expect(winner.plan == snapshot.plan)
        #expect(winner.stages == snapshot.stages)
        #expect(winner.artifacts == snapshot.artifacts)
        #expect(try await first.loadAttestedRunLedger(runID: snapshot.runID) == winner)
        #expect(try await second.loadAttestedRunLedger(runID: snapshot.runID) == winner)
    }

    @Test
    func competingResumersPrepareAndExecuteOnlyTheWinner() async throws {
        let root = try makeRoot()
        defer { remove(root) }
        let first = try XcircuiteWorkspaceStore(projectRoot: root)
        let second = try XcircuiteWorkspaceStore(projectRoot: root)
        let workspaceID = try FlowWorkspaceID(rawValue: "resume-contention-workspace")
        let producer = try ProducerIdentity(kind: .library, identifier: "resume-test", version: "1")
        let request = FlowOperationRequest(workspaceID: workspaceID, runID: "resume-contention",
            intent: "Resume one execution", stages: [.init(stageID: "verify", displayName: "Verify")])
        let initial = DefaultFlowOrchestrator(infrastructure: first, ledgerPersistence: first,
            producer: producer, progressStore: FlowRunProgressStore(persistence: first))
        let failed = try await initial.run(request: request, toolRegistry: ToolRegistry(),
            healthResults: [:], executors: [ResumeInitialFailureExecutor()])
        #expect(failed.status == .failed)
        let snapshot = try await first.loadAttestedRunLedger(runID: request.runID)
        let preparer = ResumeAdmissionPreparer(store: first)
        let executor = ResumeAdmissionExecutor()
        let resumers = [first, second].map { store in
            DefaultFlowRunResumer(loader: ResumeSnapshotLoader(ledger: snapshot),
                orchestrator: DefaultFlowOrchestrator(infrastructure: store, ledgerPersistence: store,
                    producer: producer, progressStore: FlowRunProgressStore(persistence: store)),
                inspector: DefaultFlowRunLedgerInspector(reviewBundler: DefaultFlowRunReviewBundler(
                    loader: store, persistence: store)), artifactPersistence: store,
                artifactLocationValidator: DefaultFlowRunArtifactLocationValidator(storagePrefix: ".xcircuite"))
        }
        let resumeRequest = FlowRunResumeRequest(workspaceID: workspaceID, runID: request.runID)
        let outcomes = await withTaskGroup(of: Bool.self) { group in
            for resumer in resumers {
                group.addTask {
                    do {
                        let result = try await resumer.resumeRun(request: resumeRequest,
                            toolRegistry: ToolRegistry(), healthResults: [:], executors: [executor],
                            toolchainProfile: nil, artifactPreparer: preparer)
                        #expect(result.result.status == .succeeded)
                        return true
                    } catch let error as FlowRunLedgerPersistenceError {
                        guard case .concurrentUpdate = error else {
                            Issue.record("Unexpected competing resume refusal: \(error)")
                            return false
                        }
                        return false
                    } catch {
                        Issue.record("Unexpected competing resume error: \(error)")
                        return false
                    }
                }
            }
            var results: [Bool] = []
            for await result in group { results.append(result) }
            return results
        }
        #expect(outcomes.filter { $0 }.count == 1)
        #expect(await preparer.count == 1)
        #expect(await executor.count == 1)
        let final = try await second.loadAttestedRunLedger(runID: request.runID)
        #expect(final.runManifest.status == .succeeded)
        #expect(final.stages.first?.status == .succeeded)
        let prepared = try #require(final.artifacts.first { $0.logicalID == "winner-preparation" })
        let output = try #require(final.artifacts.first { $0.logicalID == "winner-output" })
        #expect(try await first.loadArtifactContent(for: prepared) == Data("prepared once".utf8))
        #expect(try await second.loadArtifactContent(for: output) == Data("executed once".utf8))
    }

    @Test(arguments: ["payload", "location"])
    func admissionRejectsAValidBindingThatIsNotTheCanonicalPlan(change: String) async throws {
        let root = try makeRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let snapshot = try await makeFailedRun(store: store, changedPlan: change)
        let binding = try #require(snapshot.artifacts.first { $0.logicalID == "run-plan" })
        let plan = try #require(snapshot.plan)
        await #expect(throws: FlowRunLedgerPersistenceError.protectedProjectionMutation(
            runID: snapshot.runID, field: "plan"
        )) {
            try await FlowRunLedgerCoordinator(persistence: store).admitResume(
                snapshot, plan: plan, expectedPlan: binding
            )
        }
        #expect(try await store.loadRunLedger(runID: snapshot.runID) == snapshot)
    }

    @Test
    func admissionAttestsUnrelatedRetainedBytesBeforeChangingStatus() async throws {
        let root = try makeRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let snapshot = try await makeFailedRun(store: store)
        let plan = try #require(snapshot.plan)
        let binding = try #require(snapshot.artifacts.first { $0.logicalID == "run-plan" })
        let retained = try #require(snapshot.artifacts.first { $0.logicalID == "retained-report" })
        try Data("tampered".utf8).write(to: root.appending(path: retained.path), options: .atomic)
        do {
            _ = try await FlowRunLedgerCoordinator(persistence: store).admitResume(
                snapshot, plan: plan, expectedPlan: binding
            )
            Issue.record("Corrupted retained evidence must refuse admission.")
        } catch let error as FlowRunLedgerPersistenceError {
            guard case .artifactIntegrityFailure(let path, _) = error else {
                Issue.record("Unexpected refusal: \(error)")
                return
            }
            #expect(path == retained.path)
        }
        #expect(try await store.loadRunLedger(runID: snapshot.runID) == snapshot)
    }

    @Test
    func durableAdmissionRecoveryPreventsASecondWinner() async throws {
        let root = try makeRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let snapshot = try await makeFailedRun(store: store)
        let plan = try #require(snapshot.plan)
        let binding = try #require(snapshot.artifacts.first { $0.logicalID == "run-plan" })
        let interrupted = try XcircuiteWorkspaceStore(projectRoot: root, transactionFault: .afterJournalWrite)
        do {
            _ = try await FlowRunLedgerCoordinator(persistence: interrupted).admitResume(
                snapshot, plan: plan, expectedPlan: binding
            )
            Issue.record("The injected commit interruption must be observable.")
        } catch let error as FlowRunLedgerPersistenceError {
            guard case .storageFailed = error else {
                Issue.record("Unexpected interruption: \(error)")
                return
            }
        }
        let recovered = try await store.loadAttestedRunLedger(runID: snapshot.runID)
        #expect(recovered.runManifest.status == .running)
        #expect(recovered.runManifest.revision == snapshot.runManifest.revision + 1)
        await #expect(throws: FlowRunLedgerPersistenceError.concurrentUpdate(
            runID: snapshot.runID,
            expectedRevision: snapshot.runManifest.revision,
            actualRevision: recovered.runManifest.revision
        )) {
            try await FlowRunLedgerCoordinator(persistence: store).admitResume(
                snapshot, plan: plan, expectedPlan: binding
            )
        }
        #expect(try await store.loadRunLedger(runID: snapshot.runID) == recovered)
    }

    private func makeFailedRun(
        store: XcircuiteWorkspaceStore,
        changedPlan: String? = nil
    ) async throws -> FlowRunLedger {
        let runID = "resume-admission"
        try await prepareTestRun(runID: runID, store: store)
        let plan = FlowRunPlan(runID: runID, intent: "Verify exact resume ownership", stages: [
            FlowStageDefinition(stageID: "verify", displayName: "Verify")
        ])
        var persistedPlan = plan
        if changedPlan == "payload" { persistedPlan.intent = "A different retained plan" }
        _ = try await store.persistRunControlArtifact(
            content: JSONEncoder().encode(persistedPlan),
            logicalID: "run-plan",
            relativePath: ArtifactRelativePath(segments: [
                ".xcircuite", "runs", runID,
                changedPlan == "location" ? "other-plan.json" : "plan.json"
            ]),
            descriptor: ArtifactDescriptor(role: .input, kind: .other, format: .json),
            runID: runID,
            mode: .immutable
        )
        _ = try await store.persistArtifact(
            content: Data("retained evidence".utf8),
            logicalID: "retained-report",
            relativePath: ArtifactRelativePath(segments: [".xcircuite", "runs", runID, "report.json"]),
            descriptor: ArtifactDescriptor(role: .output, kind: .report, format: .json),
            runID: runID,
            producer: nil,
            mode: .immutable
        )
        let coordinator = FlowRunLedgerCoordinator(persistence: store)
        _ = try await coordinator.transition(runID: runID, to: .running, binding: plan)
        return try await coordinator.finalizeFailure(
            runID: runID,
            stages: [FlowStageResult(stageID: "verify", status: .failed, diagnostics: [
                FlowDiagnostic(severity: .error, code: "RESUME_ADMISSION_TEST_INITIAL_FAILURE",
                    message: "The deliberate initial verification failure permits testing resume admission.")
            ])],
            toolchain: FlowToolchainManifest(runID: runID, stages: [
                FlowToolchainStageRecord(stageID: "verify", executorToolID: "resume-test")
            ]),
            provenance: ExecutionProvenance(
                producer: ProducerIdentity(kind: .library, identifier: "resume-test", version: "1"),
                startedAt: .init(secondsSinceUnixEpoch: 1_700_000_000),
                completedAt: .init(secondsSinceUnixEpoch: 1_700_000_001)
            )
        )
    }

    private func capture(
        _ operation: @Sendable () async throws -> FlowRunLedger
    ) async throws -> Result<FlowRunLedger, FlowRunLedgerPersistenceError> {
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

private struct ResumeSnapshotLoader: FlowRunLedgerLoading {
    let ledger: FlowRunLedger

    func loadRunLedger(runID: String) async throws -> FlowRunLedger { ledger }
}

private struct ResumeInitialFailureExecutor: FlowStageExecutor {
    let stageID = "verify"
    let toolID = "resume-test"

    func execute(stage: FlowStageDefinition, context: FlowExecutionContext) async throws -> FlowStageResult {
        FlowStageResult(stageID: stageID, status: .failed, diagnostics: [
            FlowDiagnostic(severity: .error, code: "RESUME_ADMISSION_TEST_INITIAL_FAILURE",
                message: "The deliberate initial verification failure permits testing resume admission.")
        ])
    }
}

private actor ResumeAdmissionPreparer: FlowRunArtifactPreparing {
    let store: XcircuiteWorkspaceStore
    private(set) var count = 0

    init(store: XcircuiteWorkspaceStore) { self.store = store }

    func prepareArtifacts(runID: String, workspaceID: FlowWorkspaceID) async throws -> [FlowArtifactBinding] {
        count += 1
        return [try await store.persistArtifact(content: Data("prepared once".utf8),
            logicalID: "winner-preparation",
            relativePath: ArtifactRelativePath(segments: [".xcircuite", "runs", runID, "prepared.txt"]),
            descriptor: ArtifactDescriptor(role: .output, kind: .report, format: .text),
            runID: runID, producer: nil, mode: .replaceable)]
    }
}

private actor ResumeAdmissionExecutor: FlowStageExecutor {
    nonisolated let stageID = "verify"
    nonisolated let toolID = "resume-test"
    private(set) var count = 0

    func execute(stage: FlowStageDefinition, context: FlowExecutionContext) async throws -> FlowStageResult {
        count += 1
        let binding = try await context.infrastructure.persistArtifact(content: Data("executed once".utf8),
            logicalID: "winner-output",
            relativePath: ArtifactRelativePath(segments: [".xcircuite", "runs", context.runID, "winner.txt"]),
            descriptor: ArtifactDescriptor(role: .output, kind: .report, format: .text),
            runID: context.runID, producer: nil, mode: .replaceable)
        return FlowStageResult(stageID: stageID, status: .succeeded, artifacts: [binding])
    }
}
