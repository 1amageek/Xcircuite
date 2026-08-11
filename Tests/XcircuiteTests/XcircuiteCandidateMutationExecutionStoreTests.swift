import CircuiteFoundation
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import Testing
@testable import Xcircuite

@Suite("Candidate mutation execution artifacts")
struct XcircuiteCandidateMutationExecutionStoreTests {
    @Test("mutation plan, commit outcome, and exact revision diff remain readable")
    func persistsCompleteCandidateMutationLineage() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let fixture = try CandidateMutationExecutionFixture()
        _ = try await prepareTestRun(runID: fixture.runID, store: store)

        let artifacts = try await XcircuiteCandidateMutationExecutionStore(
            workspaceStore: store
        ).persist(fixture.execution)

        let mutationPlan = try await store.readJSON(
            DesignMutationPlan.self,
            from: artifacts.mutationPlan
        )
        let commitExecution = try await store.readJSON(
            XcircuiteCandidateCommitExecution.self,
            from: artifacts.commitExecution
        )
        let revisionDiffArtifact = try #require(artifacts.revisionDiff)
        let revisionDiff = try await store.readJSON(
            DesignRevisionDiff.self,
            from: revisionDiffArtifact
        )
        #expect(mutationPlan == fixture.execution.mutationPlan)
        #expect(commitExecution == fixture.execution.commitExecution)
        #expect(revisionDiff == fixture.execution.revisionDiff)
        #expect(revisionDiffArtifact.reference.descriptor.kind == .designDiff)
        #expect(artifacts.mutationPlan.reference != artifacts.commitExecution.reference)
    }

    @Test("committed candidate without exact revision diff is rejected")
    func rejectsCommittedCandidateWithoutRevisionDiff() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let fixture = try CandidateMutationExecutionFixture(
            includeRevisionDiff: false
        )

        await #expect(
            throws: XcircuiteCandidateMutationExecutionStoreError.self
        ) {
            _ = try await XcircuiteCandidateMutationExecutionStore(
                workspaceStore: store
            ).persist(fixture.execution)
        }
        #expect(!(try await store.workspaceItemExists(at: ".xcircuite/runs")))
    }

    @Test("mismatched mutation plan is rejected before artifact publication")
    func rejectsMismatchedMutationPlanDigest() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let fixture = try CandidateMutationExecutionFixture(
            commitMutationPlanDigest: try digest("f")
        )

        await #expect(
            throws: XcircuiteCandidateMutationExecutionStoreError.self
        ) {
            _ = try await XcircuiteCandidateMutationExecutionStore(
                workspaceStore: store
            ).persist(fixture.execution)
        }
        #expect(!(try await store.workspaceItemExists(at: ".xcircuite/runs")))
    }

    @Test("mismatched receipt schema is rejected before artifact publication")
    func rejectsMismatchedReceiptSchemaDigest() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let fixture = try CandidateMutationExecutionFixture(
            receiptSchemaDigest: try digest("e")
        )

        await #expect(
            throws: XcircuiteCandidateMutationExecutionStoreError.self
        ) {
            _ = try await XcircuiteCandidateMutationExecutionStore(
                workspaceStore: store
            ).persist(fixture.execution)
        }
        #expect(!(try await store.workspaceItemExists(at: ".xcircuite/runs")))
    }

    @Test("candidate plan to commit artifacts is retained as one idempotent action")
    func retainsCandidatePlanCommitActionLineage() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let fixture = try CandidateMutationExecutionFixture()
        _ = try await prepareTestRun(runID: fixture.runID, store: store)
        let candidatePlan = try await store.persistArtifact(
            content: Data("{}".utf8),
            logicalID: "database-candidate-plan",
            relativePath: ArtifactRelativePath(segments: [
                ".xcircuite",
                "runs",
                fixture.runID,
                "planning",
                "candidate-plan-v2.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .report,
                format: .json
            ),
            runID: fixture.runID,
            producer: nil,
            mode: .immutable
        )
        let actor = FlowRunActor(kind: .cli, identifier: "database-cli-test")
        let executionStore = XcircuiteCandidateMutationExecutionStore(
            workspaceStore: store
        )

        let first = try await executionStore.persist(
            fixture.execution,
            candidatePlanArtifact: candidatePlan,
            actor: actor
        )
        let replay = try await executionStore.persist(
            fixture.execution,
            candidatePlanArtifact: candidatePlan,
            actor: actor
        )

        #expect(replay == first)
        let actions = try await store.loadRunActions(runID: fixture.runID)
        let action = try #require(actions.first {
            $0.actionKind == "planning.execute-database-candidate-plan"
        })
        #expect(actions.filter {
            $0.actionKind == "planning.execute-database-candidate-plan"
        }.count == 1)
        #expect(action.actor == actor)
        #expect(action.status == .succeeded)
        #expect(action.inputs == [candidatePlan.reference])
        #expect(action.outputs == [
            first.mutationPlan.reference,
            first.commitExecution.reference,
            try #require(first.revisionDiff).reference,
        ])
    }

    @Test("candidate plan from another run is rejected before commit artifacts")
    func rejectsCandidatePlanFromAnotherRun() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let fixture = try CandidateMutationExecutionFixture()
        _ = try await prepareTestRun(runID: fixture.runID, store: store)
        let otherRunID = "other-candidate-mutation-run"
        _ = try await prepareTestRun(runID: otherRunID, store: store)
        let otherPlan = try await store.persistArtifact(
            content: Data("{}".utf8),
            logicalID: "database-candidate-plan",
            relativePath: ArtifactRelativePath(segments: [
                ".xcircuite",
                "runs",
                otherRunID,
                "planning",
                "candidate-plan-v2.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .report,
                format: .json
            ),
            runID: otherRunID,
            producer: nil,
            mode: .immutable
        )

        await #expect(
            throws: XcircuiteCandidateMutationExecutionStoreError.self
        ) {
            _ = try await XcircuiteCandidateMutationExecutionStore(
                workspaceStore: store
            ).persist(
                fixture.execution,
                candidatePlanArtifact: otherPlan,
                actor: FlowRunActor(kind: .cli, identifier: "database-cli-test")
            )
        }
        #expect(!(try await store.workspaceItemExists(
            at: ".xcircuite/runs/\(fixture.runID)/database-candidates"
        )))
    }

    @Test("retained import result and referenced artifacts become exact action inputs")
    func retainsExactImportStageInputs() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let fixture = try CandidateMutationExecutionFixture()
        _ = try await prepareTestRun(runID: fixture.runID, store: store)
        let sourceRunID = "\(fixture.runID)-import-source"
        _ = try await prepareTestRun(runID: sourceRunID, store: store)
        let stageID = fixture.execution.commitExecution.operationKey.operationID
        let importedArtifact = try await store.persistArtifact(
            content: Data("x".utf8),
            logicalID: "imported-stage-payload",
            relativePath: try stageArtifactPath(
                runID: sourceRunID,
                stageID: stageID,
                fileName: "payload.json"
            ),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            ),
            runID: sourceRunID,
            producer: nil,
            mode: .immutable
        )
        let stageResult = FlowStageResult(
            stageID: stageID,
            status: .succeeded,
            artifacts: [importedArtifact]
        )
        let stageResultArtifact = try await persistStageResult(
            stageResult,
            runID: sourceRunID,
            store: store
        )
        try await finalizeTestRun(
            runID: sourceRunID,
            stageResults: [stageResult],
            store: store
        )
        let retained = try await XcircuiteRetainedImportStageResultResolver(
            workspaceStore: store
        ).resolve(
            runID: sourceRunID,
            stageID: stageID,
            maximumReferencedArtifactByteCount: 1
        )
        let execution = XcircuiteCandidateMutationExecution(
            mutationPlan: fixture.execution.mutationPlan,
            commitExecution: fixture.execution.commitExecution,
            revisionDiff: fixture.execution.revisionDiff,
            importStageResult: retained.evidence
        )
        let candidatePlan = try await persistCandidatePlan(
            runID: fixture.runID,
            store: store
        )

        let stored = try await XcircuiteCandidateMutationExecutionStore(
            workspaceStore: store
        ).persist(
            execution,
            candidatePlanArtifact: candidatePlan,
            actor: FlowRunActor(kind: .cli, identifier: "stage-import-test")
        )

        #expect(stored.importStageResult == stageResultArtifact)
        #expect(stored.importStageArtifacts == [importedArtifact])
        let importStageEvidence = try #require(stored.importStageEvidence)
        let decodedEvidence = try await store.readJSON(
            XcircuiteRetainedImportStageResult.self,
            from: importStageEvidence
        )
        #expect(decodedEvidence == retained.evidence)
        let action = try #require(
            try await store.loadRunActions(runID: fixture.runID).first {
                $0.actionKind == "planning.execute-database-candidate-plan"
            }
        )
        #expect(action.inputs == [
            candidatePlan.reference,
            importStageEvidence.reference,
        ])
    }

    @Test("import result resolver rejects an artifact retained by another run")
    func resolverRejectsCrossRunImportArtifact() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "candidate-mutation-run"
        let otherRunID = "candidate-mutation-other-run"
        let stageID = "logic.import-rtl"
        _ = try await prepareTestRun(runID: runID, store: store)
        _ = try await prepareTestRun(runID: otherRunID, store: store)
        let foreignArtifact = try await store.persistArtifact(
            content: Data("x".utf8),
            logicalID: "foreign-import-payload",
            relativePath: try stageArtifactPath(
                runID: otherRunID,
                stageID: stageID,
                fileName: "payload.json"
            ),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            ),
            runID: otherRunID,
            producer: nil,
            mode: .immutable
        )
        let stageResult = FlowStageResult(
            stageID: stageID,
            status: .succeeded,
            artifacts: [foreignArtifact]
        )
        _ = try await persistStageResult(
            stageResult,
            runID: runID,
            store: store
        )
        try await finalizeTestRun(
            runID: runID,
            stageResults: [stageResult],
            store: store
        )

        await #expect(
            throws: XcircuiteRetainedImportStageResultResolutionError
                .referencedArtifactNotRetained(
                    logicalID: foreignArtifact.logicalID
                )
        ) {
            _ = try await XcircuiteRetainedImportStageResultResolver(
                workspaceStore: store
            ).resolve(
                runID: runID,
                stageID: stageID,
                maximumReferencedArtifactByteCount: 1
            )
        }
    }

    @Test("import result resolver rejects a nonterminal source run")
    func resolverRejectsNonterminalSourceRun() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "candidate-mutation-running-source"
        let stageID = "layout.command"
        _ = try await prepareTestRun(runID: runID, store: store)
        let stageResult = FlowStageResult(
            stageID: stageID,
            status: .succeeded,
            artifacts: []
        )
        _ = try await persistStageResult(
            stageResult,
            runID: runID,
            store: store
        )

        await #expect(
            throws: XcircuiteRetainedImportStageResultResolutionError
                .sourceRunNotTerminal(runID: runID, status: .created)
        ) {
            _ = try await XcircuiteRetainedImportStageResultResolver(
                workspaceStore: store
            ).resolve(
                runID: runID,
                stageID: stageID,
                maximumReferencedArtifactByteCount: 0
            )
        }
    }

    private func persistStageResult(
        _ result: FlowStageResult,
        runID: String,
        store: XcircuiteWorkspaceStore
    ) async throws -> FlowArtifactBinding {
        try await store.persistArtifact(
            content: JSONEncoder().encode(result),
            logicalID: "\(result.stageID)-result",
            relativePath: ArtifactRelativePath(segments: [
                ".xcircuite",
                "runs",
                runID,
                "stages",
                result.stageID,
                "result.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .other,
                format: .json
            ),
            runID: runID,
            producer: nil,
            mode: .immutable
        )
    }

    private func persistCandidatePlan(
        runID: String,
        store: XcircuiteWorkspaceStore
    ) async throws -> FlowArtifactBinding {
        try await store.persistArtifact(
            content: Data("{}".utf8),
            logicalID: "database-candidate-plan",
            relativePath: ArtifactRelativePath(segments: [
                ".xcircuite",
                "runs",
                runID,
                "planning",
                "candidate-plan-v2.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .report,
                format: .json
            ),
            runID: runID,
            producer: nil,
            mode: .immutable
        )
    }

    private func stageArtifactPath(
        runID: String,
        stageID: String,
        fileName: String
    ) throws -> ArtifactRelativePath {
        try ArtifactRelativePath(segments: [
            ".xcircuite",
            "runs",
            runID,
            "stages",
            stageID,
            "artifacts",
            fileName,
        ])
    }

    private func makeTemporaryRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(
            path: UUID().uuidString,
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        return root
    }

    private func remove(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            Issue.record(
                "Failed to clean up candidate mutation fixture: \(error.localizedDescription)"
            )
        }
    }

    private func digest(_ character: Character) throws -> ContentDigest {
        try ContentDigest(
            algorithm: .sha256,
            hexadecimalValue: String(repeating: character, count: 64)
        )
    }
}

private struct CandidateMutationExecutionFixture: Sendable {
    let runID = "candidate-mutation-run"
    let execution: XcircuiteCandidateMutationExecution

    init(
        commitMutationPlanDigest: ContentDigest? = nil,
        receiptSchemaDigest: ContentDigest? = nil,
        includeRevisionDiff: Bool = true
    ) throws {
        let databaseID = try DesignDatabaseID(high: 81, low: 1)
        let subjectScopeID = try DesignAuthorizationSubjectScopeID(high: 81, low: 2)
        let baseRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 81, low: 3)
        )
        let candidateRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 81, low: 4)
        )
        let dependencyRootDigest = try Self.digest("1")
        let semanticGraphDigest = try Self.digest("2")
        let mutationPlanDigest = try Self.digest("3")
        let requestDigest = try Self.digest("4")
        let operationID = try DesignDatabaseOperationID(
            rawValue: "candidate-mutation-operation"
        )
        let operation = DesignDatabaseOperationReference(
            databaseID: databaseID,
            authorizationSubjectScopeID: subjectScopeID,
            operationID: operationID
        )
        let scope = try XcircuiteDesignEditScope(
            targetMountID: XcircuiteDatabaseMountID(rawValue: "design"),
            databaseID: databaseID,
            baseRevision: baseRevision,
            dependencyRootDigest: dependencyRootDigest,
            semanticGraphDigest: semanticGraphDigest,
            resolutionEvidenceDigest: try Self.digest("5"),
            operationID: operationID,
            budget: XcircuiteDesignEditBudget(
                maximumPayloadByteCount: 1,
                maximumPrimitiveMutationCount: 1,
                maximumValidationWorkUnitCount: 1
            )
        )
        let mutationPlan = DesignMutationPlan(
            databaseID: databaseID,
            baseRevision: baseRevision,
            designSchemaBundleDigest: try Self.digest("6"),
            dependencyRootDigest: dependencyRootDigest,
            semanticDependencyGraphDigest: semanticGraphDigest,
            sourceEvidenceDigest: try Self.digest("7"),
            budget: try DesignMutationPlanBudget(
                maximumSegmentCount: 1,
                maximumPayloadByteCount: 1,
                maximumPreparedWriteCount: 1,
                maximumValidationReadCount: 1
            ),
            segments: [],
            planDigest: mutationPlanDigest
        )
        let receipt = DesignCommitReceipt(
            operation: operation,
            requestDigest: requestDigest,
            planDigest: mutationPlanDigest,
            baseRevision: baseRevision,
            candidateRevision: candidateRevision,
            stateDigest: try Self.digest("8"),
            changeSetDigest: try Self.digest("9"),
            designSchemaBundleDigest: receiptSchemaDigest
                ?? mutationPlan.designSchemaBundleDigest,
            dependencyRootDigest: dependencyRootDigest,
            semanticDependencyGraphDigest: semanticGraphDigest,
            facetRoots: [],
            outcomeDigest: try Self.digest("a")
        )
        let commit = XcircuiteCandidateCommitExecution(
            runID: runID,
            candidatePlanID: "candidate-plan",
            operationKey: XcircuiteOperationKey(
                domainID: "logic",
                operationID: "logic.import-rtl"
            ),
            handlerVersion: "3.0.0",
            editScope: scope,
            mutationPlanDigest: commitMutationPlanDigest ?? mutationPlanDigest,
            requestDigest: requestDigest,
            commitResult: .committed(receipt),
            verificationRequirements: [],
            reconciliationCheckCount: 0
        )
        execution = XcircuiteCandidateMutationExecution(
            mutationPlan: mutationPlan,
            commitExecution: commit,
            revisionDiff: includeRevisionDiff
                ? DesignRevisionDiff(
                    fromRevision: baseRevision,
                    toRevision: candidateRevision,
                    stateChanged: true,
                    schemaChanged: false,
                    dependencyRootChanged: false,
                    semanticDependencyGraphChanged: false,
                    facetChanges: [],
                    resourceReport: DesignRevisionDiffResourceReport(
                        facetComparisonCount: 0,
                        maximumFacetComparisonCount: 1
                    )
                )
                : nil
        )
    }

    private static func digest(_ character: Character) throws -> ContentDigest {
        try ContentDigest(
            algorithm: .sha256,
            hexadecimalValue: String(repeating: character, count: 64)
        )
    }
}
