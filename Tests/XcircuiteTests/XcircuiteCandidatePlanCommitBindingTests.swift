import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import Testing
@testable import Xcircuite

@Suite("Candidate commit outcome binding")
struct XcircuiteCandidatePlanCommitBindingTests {
    @Test("exact commit receipt is accepted")
    func acceptsExactCommitReceipt() async throws {
        let fixture = try CandidateCommitBindingFixture()
        let handle = CandidateCommitBindingHandle(
            fixture: fixture,
            submitResult: .committed(fixture.receipt())
        )

        let execution = try await XcircuiteCandidatePlanExecutor(
            operationRegistry: fixture.registry
        ).execute(fixture.candidatePlan, using: handle)

        guard case .committed(let receipt) = execution.commitExecution.commitResult else {
            Issue.record("Expected an exact committed result.")
            return
        }
        #expect(receipt.operation == fixture.expectedOperation)
        #expect(receipt.requestDigest == fixture.requestDigest)
        #expect(execution.revisionDiff?.fromRevision == fixture.baseRevision)
        #expect(execution.revisionDiff?.toRevision == fixture.candidateRevision)
        #expect(await handle.diffRequestCount() == 1)
        #expect(await handle.statusCheckCount() == 0)
    }

    @Test("receipt from another authorization subject scope is rejected")
    func rejectsReceiptFromAnotherSubjectScope() async throws {
        let fixture = try CandidateCommitBindingFixture()
        let foreignOperation = DesignDatabaseOperationReference(
            databaseID: fixture.databaseID,
            authorizationSubjectScopeID: try DesignAuthorizationSubjectScopeID(
                high: 502,
                low: 99
            ),
            operationID: fixture.operationID
        )
        let handle = CandidateCommitBindingHandle(
            fixture: fixture,
            submitResult: .committed(
                fixture.receipt(operation: foreignOperation)
            )
        )

        do {
            _ = try await XcircuiteCandidatePlanExecutor(
                operationRegistry: fixture.registry
            ).execute(fixture.candidatePlan, using: handle)
            Issue.record("Expected the foreign operation scope to be rejected.")
        } catch let error {
            #expect(error == .commitOutcomeScopeMismatch(field: "operation"))
        }
    }

    @Test("revision diff from another candidate is rejected")
    func rejectsRevisionDiffFromAnotherCandidate() async throws {
        let fixture = try CandidateCommitBindingFixture()
        let foreignRevision = DesignRevisionReference(
            databaseID: fixture.databaseID,
            revisionID: DesignRevisionID(high: 502, low: 99)
        )
        let handle = CandidateCommitBindingHandle(
            fixture: fixture,
            submitResult: .committed(fixture.receipt()),
            returnedDiffToRevision: foreignRevision
        )

        do {
            _ = try await XcircuiteCandidatePlanExecutor(
                operationRegistry: fixture.registry
            ).execute(fixture.candidatePlan, using: handle)
            Issue.record("Expected a foreign revision diff to be rejected.")
        } catch let error {
            #expect(error == .revisionDiffScopeMismatch(
                field: "toRevision",
                candidateRevision: fixture.candidateRevision
            ))
        }
    }

    @Test("post-commit diff failure retains the exact committed identity")
    func reportsCommittedIdentityWhenRevisionDiffFails() async throws {
        let fixture = try CandidateCommitBindingFixture()
        let handle = CandidateCommitBindingHandle(
            fixture: fixture,
            submitResult: .committed(fixture.receipt()),
            diffError: .closed
        )

        do {
            _ = try await XcircuiteCandidatePlanExecutor(
                operationRegistry: fixture.registry
            ).execute(fixture.candidatePlan, using: handle)
            Issue.record("Expected the post-commit diff failure to be reported.")
        } catch let error {
            #expect(error == .revisionDiffFailed(
                operation: fixture.expectedOperation,
                requestDigest: fixture.requestDigest,
                candidateRevision: fixture.candidateRevision,
                reason: .closed
            ))
        }
    }

    @Test("receipt with another schema digest is rejected")
    func rejectsReceiptWithAnotherSchemaDigest() async throws {
        let fixture = try CandidateCommitBindingFixture()
        let handle = CandidateCommitBindingHandle(
            fixture: fixture,
            submitResult: .committed(
                fixture.receipt(
                    schemaDigest: try CandidateCommitBindingFixture.digest("f")
                )
            )
        )

        do {
            _ = try await XcircuiteCandidatePlanExecutor(
                operationRegistry: fixture.registry
            ).execute(fixture.candidatePlan, using: handle)
            Issue.record("Expected the foreign schema digest to be rejected.")
        } catch let error {
            #expect(
                error == .commitOutcomeScopeMismatch(
                    field: "designSchemaBundleDigest"
                )
            )
        }
    }

    @Test("unknown outcome with another request digest is not reconciled")
    func rejectsForeignUnknownBeforeReconciliation() async throws {
        let fixture = try CandidateCommitBindingFixture()
        let handle = CandidateCommitBindingHandle(
            fixture: fixture,
            submitResult: .outcomeUnknown(
                DesignCommitUnknown(
                    operation: fixture.expectedOperation,
                    requestDigest: try CandidateCommitBindingFixture.digest("e")
                )
            )
        )

        do {
            _ = try await XcircuiteCandidatePlanExecutor(
                operationRegistry: fixture.registry
            ).execute(fixture.candidatePlan, using: handle)
            Issue.record("Expected the foreign request digest to be rejected.")
        } catch let error {
            #expect(error == .commitOutcomeScopeMismatch(field: "requestDigest"))
            #expect(await handle.statusCheckCount() == 0)
        }
    }

    @Test("reconciled status remains bound to the submitted operation")
    func rejectsForeignReceiptDuringReconciliation() async throws {
        let fixture = try CandidateCommitBindingFixture()
        let foreignOperation = DesignDatabaseOperationReference(
            databaseID: fixture.databaseID,
            authorizationSubjectScopeID: fixture.subjectScopeID,
            operationID: try DesignDatabaseOperationID(
                rawValue: "foreign-candidate-operation"
            )
        )
        let handle = CandidateCommitBindingHandle(
            fixture: fixture,
            submitResult: .outcomeUnknown(
                DesignCommitUnknown(
                    operation: fixture.expectedOperation,
                    requestDigest: fixture.requestDigest
                )
            ),
            statuses: [
                .committed(fixture.receipt(operation: foreignOperation)),
            ]
        )

        do {
            _ = try await XcircuiteCandidatePlanExecutor(
                operationRegistry: fixture.registry
            ).execute(fixture.candidatePlan, using: handle)
            Issue.record("Expected the reconciled foreign operation to be rejected.")
        } catch let error {
            #expect(error == .commitOutcomeScopeMismatch(field: "operation"))
            #expect(await handle.statusCheckCount() == 1)
        }
    }

    @Test("resolver-issued import capability reaches the exact candidate commit")
    func acceptsResolverIssuedImportCapability() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "candidate-import-commit-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer {
            do {
                try FileManager.default.removeItem(at: root)
            } catch {
                Issue.record(
                    "Failed to remove candidate import fixture: \(error.localizedDescription)"
                )
            }
        }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let sourceRunID = "candidate-commit-import-source"
        let stageID = "layout.command"
        _ = try await prepareTestRun(runID: sourceRunID, store: store)
        let importedArtifact = try await store.persistArtifact(
            content: Data("imported-layout".utf8),
            logicalID: "candidate-import-layout",
            relativePath: try ArtifactRelativePath(segments: [
                ".xcircuite",
                "runs",
                sourceRunID,
                "stages",
                stageID,
                "artifacts",
                "layout.gds",
            ]),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .layout,
                format: .gdsii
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
        _ = try await store.persistArtifact(
            content: JSONEncoder().encode(stageResult),
            logicalID: "\(stageID)-result",
            relativePath: try ArtifactRelativePath(segments: [
                ".xcircuite",
                "runs",
                sourceRunID,
                "stages",
                stageID,
                "result.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .other,
                format: .json
            ),
            runID: sourceRunID,
            producer: nil,
            mode: .immutable
        )
        try await finalizeTestRun(
            runID: sourceRunID,
            stageResults: [stageResult],
            store: store
        )
        let verified = try await XcircuiteRetainedImportStageResultResolver(
            workspaceStore: store
        ).resolve(
            runID: sourceRunID,
            stageID: stageID,
            maximumReferencedArtifactByteCount: 128
        )
        let fixture = try CandidateCommitBindingFixture(
            importStageResult: stageResult
        )
        let handle = CandidateCommitBindingHandle(
            fixture: fixture,
            submitResult: .committed(fixture.receipt())
        )

        let execution = try await XcircuiteCandidatePlanExecutor(
            operationRegistry: fixture.registry
        ).execute(
            fixture.candidatePlan,
            importing: verified,
            using: handle
        )

        let expectedSourceEvidenceDigest = try XcircuiteStageImportEvidenceDigest
            .digest(for: stageResult)
        #expect(execution.importStageResult == verified.evidence)
        #expect(execution.mutationPlan.sourceEvidenceDigest
            == expectedSourceEvidenceDigest)
        #expect(await handle.diffRequestCount() == 1)
        #expect(await handle.statusCheckCount() == 0)
    }
}

private struct CandidateCommitBindingFixture: Sendable {
    let databaseID: DesignDatabaseID
    let subjectScopeID: DesignAuthorizationSubjectScopeID
    let operationID: DesignDatabaseOperationID
    let expectedOperation: DesignDatabaseOperationReference
    let baseRevision: DesignRevisionReference
    let candidateRevision: DesignRevisionReference
    let schemaDigest: ContentDigest
    let dependencyDigest: ContentDigest
    let graphDigest: ContentDigest
    let requestDigest: ContentDigest
    let stateDigest: ContentDigest
    let changeSetDigest: ContentDigest
    let outcomeDigest: ContentDigest
    let capabilities: DesignCapabilitySet
    let mutationPlan: DesignMutationPlan
    let candidatePlan: XcircuiteCandidatePlan
    let registry: XcircuiteOperationRegistry

    init(importStageResult: FlowStageResult? = nil) throws {
        databaseID = try DesignDatabaseID(high: 502, low: 1)
        subjectScopeID = try DesignAuthorizationSubjectScopeID(high: 502, low: 2)
        operationID = try DesignDatabaseOperationID(
            rawValue: "candidate-commit-binding"
        )
        expectedOperation = DesignDatabaseOperationReference(
            databaseID: databaseID,
            authorizationSubjectScopeID: subjectScopeID,
            operationID: operationID
        )
        baseRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 502, low: 3)
        )
        candidateRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 502, low: 4)
        )
        schemaDigest = try Self.digest("1")
        dependencyDigest = try Self.digest("2")
        graphDigest = try Self.digest("3")
        stateDigest = try Self.digest("7")
        changeSetDigest = try Self.digest("8")
        outcomeDigest = try Self.digest("9")
        capabilities = try DesignCapabilitySet(
            [] as [DesignCapabilityDescriptor]
        )
        let planDigest = try Self.digest("4")
        let budget = try DesignMutationPlanBudget(
            maximumSegmentCount: 1,
            maximumPayloadByteCount: 128,
            maximumPreparedWriteCount: 1,
            maximumValidationReadCount: 1
        )
        mutationPlan = DesignMutationPlan(
            databaseID: databaseID,
            baseRevision: baseRevision,
            designSchemaBundleDigest: schemaDigest,
            dependencyRootDigest: dependencyDigest,
            semanticDependencyGraphDigest: graphDigest,
            sourceEvidenceDigest: try importStageResult.map {
                try XcircuiteStageImportEvidenceDigest.digest(for: $0)
            } ?? Self.digest("5"),
            budget: budget,
            segments: [],
            planDigest: planDigest
        )
        requestDigest = try DesignMutationPlanDigest.request(
            operationID: operationID,
            planDigest: planDigest,
            using: SHA256ContentDigester()
        )

        let inputData = Data("{}".utf8)
        let inputReference = try ArtifactReference(
            digest: SHA256ContentDigester().digest(data: inputData),
            byteCount: UInt64(inputData.count),
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .report,
                format: .json
            )
        )
        let inputBinding = try FlowArtifactBinding(
            logicalID: "candidate-commit-input",
            reference: inputReference,
            availability: .local(
                artifactID: inputReference.id,
                rootID: ArtifactRootID(rawValue: "candidate-commit-root"),
                relativePath: try ArtifactRelativePath(segments: [
                    "inputs",
                    "candidate.json",
                ])
            )
        )
        let inputSchemaID = "candidate-commit-test.v1"
        let operationKey: XcircuiteOperationKey
        let operationRegistration: XcircuiteOperationRegistration
        if let importStageResult {
            let importRegistration = XcircuiteStageThenImportRegistration(
                domainID: "candidate-commit-test",
                handlerVersion: "1.0.0",
                handlerIdentity: "tests.candidate-import-binding",
                spec: .layoutCommand(.init(
                    stageID: importStageResult.stageID,
                    requestPath: "requests/layout-command.json"
                )),
                inputSchemaID: inputSchemaID,
                targetFacetIDs: [try DesignFacetID(rawValue: "layout")],
                requiredVerification: [],
                importPlanner: CandidateCommitBindingImportPlanner(
                    expectedResult: importStageResult,
                    plan: mutationPlan
                ),
                proposer: CandidateCommitBindingProposer()
            )
            operationKey = importRegistration.registration.key
            operationRegistration = importRegistration.registration
            registry = try XcircuiteOperationRegistry(
                stageThenImportRegistrations: [importRegistration]
            )
        } else {
            operationKey = XcircuiteOperationKey(
                domainID: "candidate-commit-test",
                operationID: "replace"
            )
            let mutationRegistration = XcircuiteMutationRegistration(
                domainID: operationKey.domainID,
                operationID: operationKey.operationID,
                handlerVersion: "1.0.0",
                handlerIdentity: "tests.candidate-commit-binding",
                inputSchemaID: inputSchemaID,
                targetFacetIDs: [try DesignFacetID(rawValue: "logic.rtl")],
                requiredVerification: [],
                compiler: CandidateCommitBindingCompiler(plan: mutationPlan),
                proposer: CandidateCommitBindingProposer()
            )
            operationRegistration = mutationRegistration.registration
            registry = try XcircuiteOperationRegistry(
                mutationRegistrations: [mutationRegistration]
            )
        }
        let problemReference = XcircuitePlanningReference(
            refID: "planning-problem",
            kind: "planning-problem",
            artifactID: inputReference.id.description
        )
        let mutationReference = XcircuitePlanningReference(
            refID: "mutation-input",
            kind: inputSchemaID,
            artifactID: inputReference.id.description
        )
        candidatePlan = XcircuiteCandidatePlan(
            planID: "candidate-commit-plan",
            problemID: "candidate-commit-problem",
            runID: "candidate-commit-run",
            sourceProblemRef: problemReference,
            sourceReferences: [problemReference, mutationReference],
            mutationInputArtifact: inputBinding,
            editScope: try XcircuiteDesignEditScope(
                targetMountID: XcircuiteDatabaseMountID(rawValue: "design"),
                databaseID: databaseID,
                baseRevision: baseRevision,
                dependencyRootDigest: dependencyDigest,
                semanticGraphDigest: graphDigest,
                resolutionEvidenceDigest: try Self.digest("6"),
                operationID: operationID,
                budget: XcircuiteDesignEditBudget(
                    maximumPayloadByteCount: 128,
                    maximumPrimitiveMutationCount: 1,
                    maximumValidationWorkUnitCount: 1
                )
            ),
            operationKey: operationKey,
            handlerVersion: operationRegistration.handlerVersion,
            inputSchemaID: inputSchemaID,
            parameterHints: [:],
            verificationRequirements: []
        )
    }

    func receipt(
        operation: DesignDatabaseOperationReference? = nil,
        schemaDigest: ContentDigest? = nil
    ) -> DesignCommitReceipt {
        DesignCommitReceipt(
            operation: operation ?? expectedOperation,
            requestDigest: requestDigest,
            planDigest: mutationPlan.planDigest,
            baseRevision: baseRevision,
            candidateRevision: candidateRevision,
            stateDigest: stateDigest,
            changeSetDigest: changeSetDigest,
            designSchemaBundleDigest: schemaDigest ?? self.schemaDigest,
            dependencyRootDigest: dependencyDigest,
            semanticDependencyGraphDigest: graphDigest,
            facetRoots: [],
            outcomeDigest: outcomeDigest
        )
    }

    static func digest(_ character: Character) throws -> ContentDigest {
        try ContentDigest(
            algorithm: .sha256,
            hexadecimalValue: String(repeating: character, count: 64)
        )
    }
}

private struct CandidateCommitBindingImportPlanner: XcircuiteDesignImportPlanning {
    let expectedResult: FlowStageResult
    let plan: DesignMutationPlan

    func compileImportMutationPlan(
        stageResult: FlowStageResult,
        request: XcircuiteMutationPlanCompilationRequest,
        baseSnapshot: DesignReadSnapshotView
    ) async throws -> DesignMutationPlan {
        guard stageResult == expectedResult,
              request.editScope.baseRevision == baseSnapshot.revision else {
            throw CandidateCommitBindingTestError.snapshotMismatch
        }
        return plan
    }
}

private struct CandidateCommitBindingCompiler: XcircuiteMutationPlanCompiling {
    let plan: DesignMutationPlan

    func compileMutationPlan(
        _ request: XcircuiteMutationPlanCompilationRequest,
        baseSnapshot: DesignReadSnapshotView
    ) async throws -> DesignMutationPlan {
        guard request.editScope.baseRevision == baseSnapshot.revision else {
            throw CandidateCommitBindingTestError.snapshotMismatch
        }
        return plan
    }
}

private struct CandidateCommitBindingProposer: XcircuiteCandidateActionProposalMaking {
    func proposeCandidateActions(
        for draft: XcircuitePlanningProblemDraft,
        operation: XcircuiteOperationRegistration
    ) async throws -> [XcircuitePlanningCandidateAction] {
        _ = draft
        _ = operation
        return []
    }
}

private actor CandidateCommitBindingHandle: DesignDatabaseHandle {
    nonisolated let databaseID: DesignDatabaseID
    nonisolated let authorizationSubjectScopeID: DesignAuthorizationSubjectScopeID
    nonisolated let featureCapabilities: DesignCapabilitySet
    nonisolated let authorizationGrants: DesignDatabaseAuthorizationGrantSet
    nonisolated let genesisRevision: DesignRevisionReference

    private let fixture: CandidateCommitBindingFixture
    private let submitResult: DesignCommitResult
    private let returnedDiffToRevision: DesignRevisionReference?
    private let diffError: DesignDatabaseError?
    private var statuses: [DesignCommitStatus]
    private var statusChecks: UInt32 = 0
    private var diffRequests: UInt32 = 0

    init(
        fixture: CandidateCommitBindingFixture,
        submitResult: DesignCommitResult,
        statuses: [DesignCommitStatus] = [],
        returnedDiffToRevision: DesignRevisionReference? = nil,
        diffError: DesignDatabaseError? = nil
    ) {
        self.fixture = fixture
        self.submitResult = submitResult
        self.statuses = statuses
        self.returnedDiffToRevision = returnedDiffToRevision
        self.diffError = diffError
        databaseID = fixture.databaseID
        authorizationSubjectScopeID = fixture.subjectScopeID
        featureCapabilities = fixture.capabilities
        authorizationGrants = DesignDatabaseAuthorizationGrantSet([
            .read,
            .proposeCandidate,
            .inspectOwnOperationOutcome,
        ])
        genesisRevision = fixture.baseRevision
    }

    func resolve(
        _ selector: DesignRevisionSelector
    ) async throws(DesignDatabaseError) -> DesignRevisionReference {
        _ = selector
        return fixture.baseRevision
    }

    func openSnapshot(
        at revision: DesignRevisionReference
    ) async throws(DesignDatabaseError) -> any DesignReadSnapshot {
        guard revision == fixture.baseRevision else {
            throw .revisionNotFound(revision)
        }
        return try CandidateCommitBindingSnapshot(fixture: fixture)
    }

    func diff(
        _ request: DesignRevisionDiffRequest
    ) async throws(DesignDatabaseError) -> DesignRevisionDiff {
        guard request.fromRevision == fixture.baseRevision,
              request.toRevision == fixture.candidateRevision,
              request.budget.maximumFacetComparisonCount == 1 else {
            throw .corruption("The exact candidate diff request changed.")
        }
        diffRequests += 1
        if let diffError {
            throw diffError
        }
        return DesignRevisionDiff(
            fromRevision: request.fromRevision,
            toRevision: returnedDiffToRevision ?? request.toRevision,
            stateChanged: true,
            schemaChanged: false,
            dependencyRootChanged: false,
            semanticDependencyGraphChanged: false,
            facetChanges: [],
            resourceReport: DesignRevisionDiffResourceReport(
                facetComparisonCount: 0,
                maximumFacetComparisonCount: request.budget
                    .maximumFacetComparisonCount
            )
        )
    }

    func assessDisjointMerge(
        _ request: DesignDisjointMergeRequest
    ) async throws(DesignDatabaseError) -> DesignDisjointMergeAssessment {
        _ = request
        throw .closed
    }

    func submit(
        _ submission: DesignCommitSubmission
    ) async throws(DesignDatabaseError) -> DesignCommitResult {
        guard submission.operationID == fixture.operationID,
              submission.plan == fixture.mutationPlan,
              submission.requestDigest == fixture.requestDigest else {
            throw .corruption("The submitted candidate request changed.")
        }
        return submitResult
    }

    func commitStatus(
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest
    ) async throws(DesignDatabaseError) -> DesignCommitStatus {
        guard operation == fixture.expectedOperation,
              requestDigest == fixture.requestDigest else {
            throw .corruption("The reconciliation identity changed.")
        }
        statusChecks += 1
        guard !statuses.isEmpty else {
            return .inProgress
        }
        return statuses.removeFirst()
    }

    func compareAndSetReference(
        _ request: DesignReferenceUpdateRequest
    ) async throws(DesignDatabaseError) -> DesignReferenceUpdateResult {
        _ = request
        throw .closed
    }

    func referenceStatus(
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest
    ) async throws(DesignDatabaseError) -> DesignReferenceUpdateStatus {
        _ = operation
        _ = requestDigest
        throw .closed
    }

    func retain(
        _ request: DesignRevisionRetentionRequest
    ) async throws(DesignDatabaseError) -> DesignRevisionRetentionSubmission {
        _ = request
        throw .closed
    }

    func releaseRetention(
        _ request: DesignRevisionRetentionReleaseRequest
    ) async throws(DesignDatabaseError) -> DesignRevisionRetentionSubmission {
        _ = request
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
        _ = operation
        _ = requestDigest
        throw .closed
    }

    func close() async -> DesignDatabaseTermination {
        .closed
    }

    func statusCheckCount() -> UInt32 {
        statusChecks
    }

    func diffRequestCount() -> UInt32 {
        diffRequests
    }
}

private actor CandidateCommitBindingSnapshot: DesignReadSnapshot {
    nonisolated let revision: DesignRevisionReference
    nonisolated let parents: [DesignRevisionReference] = []
    nonisolated let stateDigest: ContentDigest
    nonisolated let designSchemaBundle: DesignSchemaBundle
    nonisolated let designSchemaBundleDigest: ContentDigest
    nonisolated let directDependencyLock: DesignDependencyLock
    nonisolated let dependencyRootDigest: ContentDigest
    nonisolated let semanticDependencyGraphDigest: ContentDigest
    nonisolated let facetRoots: [DesignFacetRoot] = []
    nonisolated let directChangeRootDigest: ContentDigest
    nonisolated let projectionSemantics: [DesignProjectionSemanticDescriptor] = []
    nonisolated let materializationBindings: DesignProjectionMaterializationBindingSet

    private var isClosed = false

    init(
        fixture: CandidateCommitBindingFixture
    ) throws(DesignDatabaseError) {
        revision = fixture.baseRevision
        stateDigest = fixture.schemaDigest
        designSchemaBundle = try DesignSchemaBundle(
            members: [],
            rootDigest: fixture.schemaDigest
        )
        designSchemaBundleDigest = fixture.schemaDigest
        directDependencyLock = try DesignDependencyLock(entries: [])
        dependencyRootDigest = fixture.dependencyDigest
        semanticDependencyGraphDigest = fixture.graphDigest
        directChangeRootDigest = fixture.schemaDigest
        materializationBindings = try DesignProjectionMaterializationBindingSet([])
    }

    func query(
        _ request: DesignQueryRequest
    ) async throws(DesignDatabaseError) -> DesignQueryPage {
        guard !isClosed else { throw .closed }
        throw .projectionUnavailable(request.family)
    }

    func close() async -> DesignSnapshotTermination {
        guard !isClosed else { return .alreadyClosed }
        isClosed = true
        return .closed
    }
}

private enum CandidateCommitBindingTestError: Error {
    case snapshotMismatch
}
