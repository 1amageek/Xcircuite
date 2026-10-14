import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import Testing
@testable import Xcircuite

@Suite("Database candidate promotion")
struct XcircuiteCandidatePromotionExecutorTests {
    @Test("unknown CAS outcome is reconciled and persisted once")
    func reconcilesUnknownOutcomeAndPersistsArtifact() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let fixture = try PromotionExecutionFixture()
        _ = try await prepareTestRun(runID: fixture.runID, store: store)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let authorizationContent = try encoder.encode(fixture.authorization)
        let authorizationArtifact = try await store.persistProjectArtifact(
            content: authorizationContent,
            logicalID: "candidate-promotion-authorization-fixture",
            relativePath: try ArtifactRelativePath(segments: [
                XcircuiteWorkspaceLayout.directoryName,
                "promotion-execution-inputs",
                fixture.runID,
                "authorization.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            ),
            producer: nil,
            mode: .immutable
        )
        _ = try await FlowRunLedgerCoordinator(persistence: store).register(
            runID: fixture.runID,
            artifacts: [authorizationArtifact]
        )
        let handle = try PromotionDesignDatabaseHandle(
            fixture: fixture,
            mode: .unknownThenApplied,
            grants: [.promoteReference, .inspectOwnOperationOutcome]
        )

        let execution = try await XcircuiteCandidatePromotionExecutor(
            handle: handle,
            ledger: store
        ).promote(
            authorization: fixture.authorization,
            decision: fixture.decision,
            request: fixture.request,
            operationID: fixture.operationID,
            currentTime: fixture.decisionDate
        )

        #expect(execution.record.runID == fixture.runID)
        #expect(execution.record.reconciliationCheckCount == 1)
        guard case .outcomeUnknown = execution.record.initialResult else {
            Issue.record("The initial unknown outcome was not retained.")
            return
        }
        guard case .applied(let receipt) = execution.record.status else {
            Issue.record("The reconciled promotion was not applied.")
            return
        }
        #expect(receipt.currentRevision == fixture.candidateRevision)
        #expect(await handle.compareAndSetCallCount() == 1)
        #expect(await handle.referenceStatusCallCount() == 1)
        let decoded = try await store.readJSON(
            XcircuiteCandidatePromotionRecord.self,
            from: execution.artifact
        )
        #expect(decoded == execution.record)
    }

    @Test("promotion requires outcome-inspection authority before CAS")
    func rejectsMissingReconciliationGrantBeforeMutation() async throws {
        let fixture = try PromotionExecutionFixture()
        let ledger = PromotionMemoryLedger()
        let handle = try PromotionDesignDatabaseHandle(
            fixture: fixture,
            mode: .applied,
            grants: [.promoteReference]
        )

        do {
            _ = try await XcircuiteCandidatePromotionExecutor(
                handle: handle,
                ledger: ledger
            ).promote(
                authorization: fixture.authorization,
                decision: fixture.decision,
                request: fixture.request,
                operationID: fixture.operationID,
                currentTime: fixture.decisionDate
            )
            Issue.record("Promotion without reconciliation authority must fail.")
        } catch let error {
            #expect(
                error == .database(
                    .unauthorized(
                        grant: .inspectOwnOperationOutcome,
                        subjectScopeID: fixture.subjectScopeID
                    )
                )
            )
        }
        #expect(await handle.compareAndSetCallCount() == 0)
        #expect(await ledger.persistCallCount() == 0)
    }

    @Test("promotion rejects a non-canonical applied outcome digest")
    func rejectsTamperedAppliedOutcomeDigest() async throws {
        let fixture = try PromotionExecutionFixture()
        let ledger = PromotionMemoryLedger()
        let handle = try PromotionDesignDatabaseHandle(
            fixture: fixture,
            mode: .tamperedApplied,
            grants: [.promoteReference, .inspectOwnOperationOutcome]
        )

        do {
            _ = try await XcircuiteCandidatePromotionExecutor(
                handle: handle,
                ledger: ledger
            ).promote(
                authorization: fixture.authorization,
                decision: fixture.decision,
                request: fixture.request,
                operationID: fixture.operationID,
                currentTime: fixture.decisionDate
            )
            Issue.record("A non-canonical reference receipt was accepted.")
        } catch let error {
            #expect(
                error == .resultMismatch(
                    "The applied reference receipt has a non-canonical outcome digest."
                )
            )
        }
        #expect(await handle.compareAndSetCallCount() == 1)
        #expect(await handle.referenceStatusCallCount() == 0)
        #expect(await ledger.persistCallCount() == 0)
    }

    @Test("policy decision and authorization remain separately readable")
    func persistsExactPromotionPolicyArtifacts() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let fixture = try PromotionExecutionFixture()
        _ = try await prepareTestRun(runID: fixture.runID, store: store)
        var retainedRequestArtifacts: [FlowArtifactBinding] = []
        for item in fixture.requestArtifactContents.sorted(by: {
            $0.key.logicalID < $1.key.logicalID
        }) {
            let retained = try await store.persistProjectArtifact(
                content: item.value,
                logicalID: item.key.logicalID,
                relativePath: try ArtifactRelativePath(segments: [
                    XcircuiteWorkspaceLayout.directoryName,
                    "promotion-policy-inputs",
                    fixture.runID,
                    "\(item.key.logicalID).json",
                ]),
                descriptor: item.key.descriptor,
                producer: item.key.producer,
                mode: .immutable
            )
            #expect(retained.reference == item.key.reference)
            retainedRequestArtifacts.append(retained)
        }
        _ = try await FlowRunLedgerCoordinator(persistence: store).register(
            runID: fixture.runID,
            artifacts: retainedRequestArtifacts
        )

        let artifacts = try await XcircuiteCandidatePromotionPolicyArtifactStore(
            workspaceStore: store
        ).persist(
            decision: fixture.decision,
            authorization: fixture.authorization,
            request: fixture.request,
            at: fixture.decisionDate
        )

        let decision = try await store.readJSON(
            FlowCandidatePromotionDecision.self,
            from: artifacts.decision
        )
        let authorization = try await store.readJSON(
            FlowCandidatePromotionAuthorization.self,
            from: artifacts.authorization
        )
        #expect(decision == fixture.decision)
        #expect(authorization == fixture.authorization)
        #expect(artifacts.decision.reference != artifacts.authorization.reference)
        let ledger = try await store.loadAttestedRunLedger(runID: fixture.runID)
        #expect(ledger.artifacts.contains(artifacts.decision))
        #expect(ledger.artifacts.contains(artifacts.authorization))
        #expect(
            ledger.actions.suffix(2).map(\.actionKind) == [
                "candidate.promotion.decision",
                "candidate.promotion.authorization",
            ]
        )
    }

    @Test("invalid policy binding is rejected before artifact publication")
    func rejectsInvalidPromotionPolicyBeforePersistence() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let fixture = try PromotionExecutionFixture()
        let mismatchedRequest = FlowCandidatePromotionRequest(
            evidenceBinding: fixture.request.evidenceBinding,
            evidenceBindingArtifact: fixture.request.evidenceBindingArtifact,
            designDiffArtifact: fixture.request.designDiffArtifact,
            approvalArtifacts: fixture.request.approvalArtifacts,
            targetReferenceName: "release",
            expectedGeneration: fixture.request.expectedGeneration,
            expectedRevision: fixture.request.expectedRevision
        )

        await #expect(
            throws: XcircuiteCandidatePromotionPolicyArtifactStoreError.self
        ) {
            _ = try await XcircuiteCandidatePromotionPolicyArtifactStore(
                workspaceStore: store
            ).persist(
                decision: fixture.decision,
                authorization: fixture.authorization,
                request: mismatchedRequest,
                at: fixture.decisionDate
            )
        }
        #expect(!(try await store.workspaceItemExists(at: ".xcircuite/runs")))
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
                "Failed to clean up candidate promotion fixture: \(error.localizedDescription)"
            )
        }
    }
}

private struct PromotionExecutionFixture: Sendable {
    let runID = "database-promotion-run"
    let decisionDate = Date(timeIntervalSince1970: 1_800_000_000)
    let databaseID: DesignDatabaseID
    let subjectScopeID: DesignAuthorizationSubjectScopeID
    let baseRevision: DesignRevisionReference
    let candidateRevision: DesignRevisionReference
    let semanticGraphDigest: ContentDigest
    let operationID: DesignDatabaseOperationID
    let decision: FlowCandidatePromotionDecision
    let authorization: FlowCandidatePromotionAuthorization
    let request: FlowCandidatePromotionRequest
    let requestArtifactContents: [FlowArtifactBinding: Data]

    init() throws {
        databaseID = try DesignDatabaseID(high: 91, low: 1)
        subjectScopeID = try DesignAuthorizationSubjectScopeID(high: 91, low: 2)
        baseRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 91, low: 3)
        )
        candidateRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 91, low: 4)
        )
        semanticGraphDigest = try Self.digest("1")
        operationID = try DesignDatabaseOperationID(
            rawValue: "promote-database-candidate"
        )

        let commitArtifact = try Self.binding(
            logicalID: "candidate-commit-execution",
            content: Data("commit".utf8)
        )
        let resultArtifact = try Self.binding(
            logicalID: "drc-result",
            content: Data("drc".utf8)
        )
        let stageEvidence = FlowCandidateStageEvidence(
            stageID: "drc.native",
            candidateRevision: candidateRevision,
            semanticGraphDigest: semanticGraphDigest,
            result: resultArtifact.reference,
            rawEvidence: [],
            status: .succeeded
        )
        let evidence = try FlowCandidateEvidenceBinding.contentAddressed(
            runID: runID,
            baseRevision: baseRevision,
            candidateRevision: candidateRevision,
            semanticGraphDigest: semanticGraphDigest,
            resolutionEvidenceDigest: try Self.digest("2"),
            mutationPlanDigest: try Self.digest("3"),
            commitReceipt: commitArtifact.reference,
            stageEvidence: [stageEvidence]
        )
        let evidenceArtifactContent = try JSONEncoder().encode(evidence)
        let evidenceArtifact = try Self.binding(
            logicalID: "candidate-evidence-binding",
            content: evidenceArtifactContent
        )
        let designDiffArtifactContent = try JSONEncoder().encode(DesignRevisionDiff(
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
        ))
        let designDiffArtifact = try Self.binding(
            logicalID: "candidate-design-revision-diff",
            content: designDiffArtifactContent,
            kind: .designDiff
        )
        let approvalArtifactContent = Data("approval".utf8)
        let approvalArtifact = try Self.binding(
            logicalID: "human-approval",
            content: approvalArtifactContent
        )
        decision = try FlowCandidatePromotionDecision.contentAddressed(
            decisionID: "candidate-promotion-decision",
            runID: runID,
            candidateRevision: candidateRevision,
            semanticGraphDigest: semanticGraphDigest,
            evidenceBindingDigest: evidence.bindingDigest,
            designDiff: designDiffArtifact.reference,
            verdict: .authorized,
            reasonCodes: [],
            approvals: [approvalArtifact.reference],
            policyID: "candidate-promotion-policy",
            policyVersion: "1",
            decidedAt: decisionDate
        )
        authorization = try FlowCandidatePromotionAuthorization.contentAddressed(
            authorizationID: "candidate-promotion-authorization",
            decisionID: decision.decisionID,
            decisionDigest: decision.decisionDigest,
            databaseID: databaseID,
            targetReferenceName: "main",
            expectedGeneration: 7,
            expectedRevision: baseRevision,
            desiredRevision: candidateRevision,
            semanticGraphDigest: semanticGraphDigest,
            evidenceBindingDigest: evidence.bindingDigest,
            issuedAt: decisionDate.addingTimeInterval(-1),
            expiresAt: decisionDate.addingTimeInterval(60)
        )
        request = FlowCandidatePromotionRequest(
            evidenceBinding: evidence,
            evidenceBindingArtifact: evidenceArtifact,
            designDiffArtifact: designDiffArtifact,
            approvalArtifacts: [approvalArtifact],
            targetReferenceName: "main",
            expectedGeneration: 7,
            expectedRevision: baseRevision
        )
        requestArtifactContents = [
            evidenceArtifact: evidenceArtifactContent,
            designDiffArtifact: designDiffArtifactContent,
            approvalArtifact: approvalArtifactContent,
        ]
    }

    private static func digest(_ character: Character) throws -> ContentDigest {
        try ContentDigest(
            algorithm: .sha256,
            hexadecimalValue: String(repeating: character, count: 64)
        )
    }

    fileprivate static func binding(
        logicalID: String,
        content: Data,
        kind: ArtifactKind = .report
    ) throws -> FlowArtifactBinding {
        let reference = try ArtifactReference(
            digest: SHA256ContentDigester().digest(data: content),
            byteCount: UInt64(content.count),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: kind,
                format: .json
            )
        )
        return try FlowArtifactBinding(
            logicalID: logicalID,
            reference: reference,
            availability: .local(
                artifactID: reference.id,
                rootID: ArtifactRootID(rawValue: "candidate-promotion-test"),
                relativePath: ArtifactRelativePath(segments: ["\(logicalID).json"])
            )
        )
    }
}

private actor PromotionDesignDatabaseHandle: DesignDatabaseHandle {
    enum Mode: Sendable {
        case applied
        case tamperedApplied
        case unknownThenApplied
    }

    nonisolated let databaseID: DesignDatabaseID
    nonisolated let authorizationSubjectScopeID: DesignAuthorizationSubjectScopeID
    nonisolated let featureCapabilities: DesignCapabilitySet
    nonisolated let authorizationGrants: DesignDatabaseAuthorizationGrantSet
    nonisolated let genesisRevision: DesignRevisionReference

    private let fixture: PromotionExecutionFixture
    private let mode: Mode
    private var compareAndSetCalls = 0
    private var referenceStatusCalls = 0

    init(
        fixture: PromotionExecutionFixture,
        mode: Mode,
        grants: [DesignDatabaseAuthorizationGrant]
    ) throws {
        self.fixture = fixture
        self.mode = mode
        databaseID = fixture.databaseID
        authorizationSubjectScopeID = fixture.subjectScopeID
        featureCapabilities = try DesignCapabilitySet([])
        authorizationGrants = DesignDatabaseAuthorizationGrantSet(grants)
        genesisRevision = fixture.baseRevision
    }

    func compareAndSetCallCount() -> Int { compareAndSetCalls }

    func referenceStatusCallCount() -> Int { referenceStatusCalls }

    func compareAndSetReference(
        _ request: DesignReferenceUpdateRequest
    ) async throws(DesignDatabaseError) -> DesignReferenceUpdateResult {
        compareAndSetCalls += 1
        let operation = DesignDatabaseOperationReference(
            databaseID: databaseID,
            authorizationSubjectScopeID: authorizationSubjectScopeID,
            operationID: request.operationID
        )
        switch mode {
        case .applied:
            return .applied(try receipt(operation: operation, request: request))
        case .tamperedApplied:
            let canonical = try receipt(operation: operation, request: request)
            return .applied(DesignReferenceUpdateReceipt(
                operation: canonical.operation,
                name: canonical.name,
                previousRevision: canonical.previousRevision,
                currentRevision: canonical.currentRevision,
                generation: canonical.generation,
                outcomeDigest: fixture.semanticGraphDigest
            ))
        case .unknownThenApplied:
            return .outcomeUnknown(
                DesignReferenceUpdateUnknown(
                    operation: operation,
                    requestDigest: request.requestDigest
                )
            )
        }
    }

    func referenceStatus(
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest
    ) async throws(DesignDatabaseError) -> DesignReferenceUpdateStatus {
        referenceStatusCalls += 1
        let request = DesignReferenceUpdateRequest(
            operationID: operation.operationID,
            name: .main,
            expectedGeneration: fixture.authorization.expectedGeneration,
            expectedRevision: fixture.baseRevision,
            desiredRevision: fixture.candidateRevision,
            requestDigest: requestDigest
        )
        return .applied(try receipt(operation: operation, request: request))
    }

    private func receipt(
        operation: DesignDatabaseOperationReference,
        request: DesignReferenceUpdateRequest
    ) throws(DesignDatabaseError) -> DesignReferenceUpdateReceipt {
        let generation = request.expectedGeneration + 1
        return DesignReferenceUpdateReceipt(
            operation: operation,
            name: request.name,
            previousRevision: request.expectedRevision,
            currentRevision: request.desiredRevision,
            generation: generation,
            outcomeDigest: try DesignReferenceUpdateDigest.appliedOutcome(
                operation: operation,
                requestDigest: request.requestDigest,
                name: request.name,
                previousRevision: request.expectedRevision,
                currentRevision: request.desiredRevision,
                generation: generation,
                using: SHA256ContentDigester()
            )
        )
    }

    func resolve(
        _ selector: DesignRevisionSelector
    ) async throws(DesignDatabaseError) -> DesignRevisionReference {
        throw .closed
    }

    func openSnapshot(
        at revision: DesignRevisionReference
    ) async throws(DesignDatabaseError) -> any DesignReadSnapshot {
        throw .closed
    }

    func diff(
        _ request: DesignRevisionDiffRequest
    ) async throws(DesignDatabaseError) -> DesignRevisionDiff {
        throw .closed
    }

    func assessDisjointMerge(
        _ request: DesignDisjointMergeRequest
    ) async throws(DesignDatabaseError) -> DesignDisjointMergeAssessment {
        throw .closed
    }

    func submit(
        _ submission: DesignCommitSubmission
    ) async throws(DesignDatabaseError) -> DesignCommitResult {
        throw .closed
    }

    func commitStatus(
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest
    ) async throws(DesignDatabaseError) -> DesignCommitStatus {
        throw .closed
    }

    func retain(
        _ request: DesignRevisionRetentionRequest
    ) async throws(DesignDatabaseError) -> DesignRevisionRetentionSubmission {
        throw .closed
    }

    func releaseRetention(
        _ request: DesignRevisionRetentionReleaseRequest
    ) async throws(DesignDatabaseError) -> DesignRevisionRetentionSubmission {
        throw .closed
    }

    func currentRetentionClaim(
        claimID: DesignRevisionRetentionID
    ) async throws(DesignDatabaseError) -> DesignRevisionRetentionClaim? {
        throw .closed
    }

    func retentionStatus(
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest
    ) async throws(DesignDatabaseError) -> DesignRevisionRetentionStatus {
        throw .closed
    }

    func close() async -> DesignDatabaseTermination { .closed }
}

private actor PromotionMemoryLedger: XcircuiteCandidatePromotionLedgerPersisting {
    private var records: [XcircuiteCandidatePromotionRecord] = []

    func persistCandidatePromotion(
        _ record: XcircuiteCandidatePromotionRecord
    ) async throws -> FlowArtifactBinding {
        records.append(record)
        let content = try JSONEncoder().encode(record)
        return try PromotionExecutionFixture.binding(
            logicalID: "candidate-promotion-record",
            content: content
        )
    }

    func persistCallCount() -> Int { records.count }
}
