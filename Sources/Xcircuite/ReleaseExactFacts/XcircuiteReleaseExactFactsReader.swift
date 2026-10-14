import CircuiteFoundation
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import ReleaseCore
import ReleaseEngine

/// Authenticated observations retain exact database leases until explicit close.
public actor XcircuiteReleaseExactFactsReader: ReleaseExactFactsReading {
    private let rootRevision: DesignRevisionReference
    private let commitArtifact: FlowArtifactBinding
    private let runID: String
    private let store: XcircuiteWorkspaceStore
    private let session: XcircuiteWorkspaceSession
    private let budget: XcircuiteDependencyResolutionBudget
    private var snapshots: [any DesignReadSnapshot] = []
    private var closed = false

    private init(rootRevision: DesignRevisionReference, commitArtifact: FlowArtifactBinding,
        runID: String, store: XcircuiteWorkspaceStore, session: XcircuiteWorkspaceSession,
        budget: XcircuiteDependencyResolutionBudget) {
        self.rootRevision = rootRevision; self.commitArtifact = commitArtifact
        self.runID = runID; self.store = store; self.session = session; self.budget = budget
    }

    public static func open(runID: String, rootCommit: FlowArtifactBinding,
        workspaceStore: XcircuiteWorkspaceStore, workspaceSession: XcircuiteWorkspaceSession,
        budget: XcircuiteDependencyResolutionBudget) async throws -> XcircuiteReleaseExactFactsReader {
        let ledger = try await workspaceStore.loadAttestedRunLedger(runID: runID)
        guard ledger.artifacts.contains(rootCommit), rootCommit.logicalID == "candidate-commit-execution",
              rootCommit.reference.byteCount <= budget.maximumArtifactTotalByteCount else {
            throw XcircuiteRuntimeError.invalidConfiguration("Release root commit is not an exact retained run input.")
        }
        let commit = try await workspaceStore.readJSON(XcircuiteCandidateCommitExecution.self, from: rootCommit)
        guard commit.runID == runID, case .committed(let receipt) = commit.commitResult,
              receipt.requestDigest == commit.requestDigest,
              receipt.planDigest == commit.mutationPlanDigest else {
            throw XcircuiteRuntimeError.invalidConfiguration("Release root requires a completed exact candidate commit.")
        }
        let handle = try await workspaceSession.releaseHandle(databaseID: receipt.candidateRevision.databaseID)
        guard handle.authorizationSubjectScopeID == receipt.operation.authorizationSubjectScopeID,
              handle.authorizationGrants.contains(.inspectOwnOperationOutcome),
              case .committed(let authenticated) = try await handle.commitStatus(
                operation: receipt.operation, requestDigest: commit.requestDigest), authenticated == receipt else {
            throw XcircuiteRuntimeError.invalidConfiguration("Release root commit was not authenticated by its database.")
        }
        return Self(rootRevision: authenticated.candidateRevision, commitArtifact: rootCommit,
            runID: runID, store: workspaceStore, session: workspaceSession, budget: budget)
    }

    public func readGraph() async throws -> ReleaseResolvedGraphFacts {
        guard !closed else { throw XcircuiteRuntimeError.invalidConfiguration("Release facts reader is closed.") }
        let started = Date()
        let resolution = try await session.resolveReleaseGraph(rootRevision: rootRevision, budget: budget)
        guard !closed else {
            for snapshot in resolution.retainedSnapshots { _ = await snapshot.close() }
            throw XcircuiteRuntimeError.invalidConfiguration("Release facts closed during resolution.")
        }
        snapshots.append(contentsOf: resolution.retainedSnapshots)
        var revisions: [ReleaseDatabaseRevisionBinding] = []
        for node in resolution.graph.nodes {
            guard case .databaseRevision(let revision, _, _) = node.target else { continue }
            revisions.append(.init(databaseRole: revision == rootRevision ? "design" : node.semanticRole,
                revision: revision))
        }
        var evidence = [commitArtifact.reference]
        for record in resolution.retentionRecords {
            if case .verified(_, let reference) = record.outcome, !evidence.contains(reference) { evidence.append(reference) }
        }
        for record in resolution.interfaceRecords {
            if !evidence.contains(record.evidenceReference) { evidence.append(record.evidenceReference) }
        }
        return .init(rootRevision: rootRevision, dependencyIdentity: resolution.semanticIdentity,
            databaseRevisions: revisions, retainedEvidence: evidence,
            observationStartedAt: started, observationCompletedAt: Date())
    }

    public func readRetention(for receipt: DesignRevisionRetentionReceipt) async throws -> ReleaseRetentionFacts {
        guard !closed else { throw XcircuiteRuntimeError.invalidConfiguration("Release facts reader is closed.") }
        let handle = try await session.releaseHandle(databaseID: receipt.revision.databaseID)
        guard handle.authorizationSubjectScopeID == receipt.operation.authorizationSubjectScopeID,
              handle.authorizationGrants.contains(.inspectOwnOperationOutcome) else {
            throw XcircuiteRuntimeError.invalidConfiguration("Release retention is outside the authenticated subject scope.")
        }
        let ledger = try await store.loadAttestedRunLedger(runID: runID)
        var requests: [DesignRevisionRetentionRequest] = []
        for binding in ledger.artifacts where binding.logicalID == "database-retention-request" {
            guard binding.reference.byteCount <= budget.maximumArtifactTotalByteCount else {
                throw XcircuiteRuntimeError.invalidConfiguration("Retained retention intent exceeds the release read budget.")
            }
            let request = try await store.readJSON(DesignRevisionRetentionRequest.self, from: binding)
            if request.operationID == receipt.operation.operationID,
               request.claimID == receipt.claimID, request.revision == receipt.revision { requests.append(request) }
        }
        guard requests.count == 1, let request = requests.first else {
            throw XcircuiteRuntimeError.invalidConfiguration("Release requires one exact retained original retention intent.")
        }
        let status = try await handle.retentionStatus(operation: receipt.operation, requestDigest: request.requestDigest)
        let claim = try await handle.currentRetentionClaim(claimID: receipt.claimID)
        return .init(retainedRequest: request, operationStatus: status, currentClaim: claim, observedAt: Date())
    }

    public func close() async -> XcircuiteWorkspaceTermination {
        closed = true
        let held = snapshots
        snapshots.removeAll()
        for snapshot in held { _ = await snapshot.close() }
        return await session.shutdown()
    }
}
