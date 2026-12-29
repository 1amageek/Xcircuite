import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignDatabaseRuntime
import DesignFlowKernel
import Foundation
import PhysicalDesignCore
import PhysicalDesignDatabaseRuntimeAdapter
import PhysicalInverterCharacterizationSupport
import Testing
import Xcircuite

@Suite("Same-base physical inverter candidate lifecycle", .timeLimit(.minutes(5)))
struct PhysicalInverterPhysicalCandidateFlowTests {
    @Test func explicitRouteCeilingRejectsBeforeDEFPublication() async throws {
        let fixture = try await PhysicalCandidateFixture.write()
        defer { fixture.cleanup() }
        let result = try await fixture.route(name: "bounded", base: nil, delta: 0,
            maximumChecks: 65_536, expectedStatus: .blocked)
        let stage = try #require(result.stages.last)
        #expect(stage.status == .blocked)
        #expect(stage.diagnostics.contains { $0.code == "routing_candidate_budget_exhausted" })
        #expect(!stage.artifacts.contains { $0.format == .def })
        try fixture.originals()
    }

    @Test func sameBaseNativeCandidateRepairReviewAndCollection() async throws {
        let fixture = try await PhysicalCandidateFixture.write()
        defer { fixture.cleanup() }
        let database = try await PhysicalCandidateDatabase.create(fixture: fixture)
        do {
            let prerequisites = try await database.seed()
            let baseline = try await fixture.produce(name: "baseline", base: nil, delta: 0)
            let source: XcircuiteFlowStageExecutorSpec = .physicalDesign(.init(stageID: "physical.global-route",
                requestInput: .artifact(baseline.request), allowedStages: [.globalRouting]))
            let seedRegistry = try XcircuiteOperationRegistry(stageThenImportRegistrations:
                XcircuiteStageImportRegistrations.make(executors: [source], inputReader: fixture.store))
            let seeded = try await database.importCandidate(baseline, base: prerequisites.revision, name: "baseline", registry: seedRegistry)
            let generation = try await database.promoteSeed(seeded.revision, base: prerequisites.revision,
                generation: prerequisites.generation, name: "physical-baseline")
            let base = seeded.revision
            let originalState = try await database.read(base)
            let rejectedSource = try await fixture.produce(name: "rejected", base: originalState.snapshot, delta: 200)
            let rejectedFeedback = try await PhysicalCandidateFeedback.prepare(fixture: fixture, produced: rejectedSource, name: "rejected")
            let rejectedRegistry = try rejectedFeedback.registry()
            let rejected = try await database.importCandidate(rejectedSource, base: base, name: "rejected", registry: rejectedRegistry)
            let rejectedClaim = try await database.retain(rejected)
            let rejectedVerification = try await rejectedFeedback.verify(execution: rejected.execution, artifacts: rejected.artifacts, registry: rejectedRegistry)
            #expect(try await database.handle.resolve(.named(.main)) == base)
            let rejectedReview = try await review(candidate: rejected, verification: rejectedVerification,
                verdict: .rejected, base: base, generation: generation, fixture: fixture)
            #expect(rejectedReview.decision.verdict == .rejected)
            await #expect(throws: DefaultFlowCandidatePromotionAuthorizerError.decisionNotAuthorized) {
                _ = try await rejectedReview.authorizer.issuePromotionAuthorization(for: rejectedReview.decision, request: rejectedReview.request)
            }
            #expect(try await database.handle.resolve(.named(.main)) == base)

            // The repair is another child of the same base, never a child of the rejected candidate.
            let acceptedSource = try await fixture.produce(name: "accepted", base: originalState.snapshot, delta: 400)
            let acceptedFeedback = try await PhysicalCandidateFeedback.prepare(fixture: fixture, produced: acceptedSource, name: "accepted")
            let acceptedRegistry = try acceptedFeedback.registry()
            let accepted = try await database.importCandidate(acceptedSource, base: base, name: "accepted", registry: acceptedRegistry)
            let acceptedClaim = try await database.retain(accepted)
            let acceptedVerification = try await acceptedFeedback.verify(execution: accepted.execution, artifacts: accepted.artifacts, registry: acceptedRegistry)
            #expect(accepted.revision != rejected.revision)
            #expect(accepted.change.editScope.baseRevision == rejected.change.editScope.baseRevision)
            #expect(try await database.handle.resolve(.named(.main)) == base)
            let acceptedReview = try await review(candidate: accepted, verification: acceptedVerification,
                verdict: .approved, base: base, generation: generation, fixture: fixture)
            #expect(acceptedReview.decision.verdict == .authorized)
            let authorization = try await acceptedReview.authorizer.issuePromotionAuthorization(
                for: acceptedReview.decision, request: acceptedReview.request)
            let policyArtifacts = try await XcircuiteCandidatePromotionPolicyArtifactStore(workspaceStore: fixture.store).persist(
                decision: acceptedReview.decision, authorization: authorization, request: acceptedReview.request, at: Date())
            #expect(try await fixture.store.readJSON(FlowCandidatePromotionDecision.self, from: policyArtifacts.decision) == acceptedReview.decision)
            #expect(try await fixture.store.readJSON(FlowCandidatePromotionAuthorization.self, from: policyArtifacts.authorization) == authorization)
            let policyDescriptor = ArtifactDescriptor(role: .output, kind: .report, format: .json)
            let decisionBytes = try PhysicalInverterCharacterizationFixture.encode(acceptedReview.decision)
            let authorizationBytes = try PhysicalInverterCharacterizationFixture.encode(authorization)
            #expect(policyArtifacts.decision.reference == (try ArtifactReference(
                digest: SHA256ContentDigester().digest(data: decisionBytes), byteCount: UInt64(decisionBytes.count), descriptor: policyDescriptor)))
            #expect(policyArtifacts.authorization.reference == (try ArtifactReference(
                digest: SHA256ContentDigester().digest(data: authorizationBytes), byteCount: UInt64(authorizationBytes.count), descriptor: policyDescriptor)))
            let promotion = try await XcircuiteCandidatePromotionExecutor(handle: database.handle, ledger: fixture.store).promote(
                authorization: authorization, decision: acceptedReview.decision, request: acceptedReview.request,
                operationID: DesignDatabaseOperationID(rawValue: "promote-accepted"))
            guard case .applied(let receipt) = promotion.record.status else { throw Failure.promotionNotApplied }
            #expect(receipt.previousRevision == base && receipt.currentRevision == accepted.revision)
            #expect(receipt.generation == generation + 1)
            #expect(try await database.handle.resolve(.named(.main)) == accepted.revision)
            let staleOperation = try DesignDatabaseOperationID(rawValue: "stale-rejected-cas")
            let staleDigest = try DesignReferenceUpdateDigest.request(operationID: staleOperation, name: .main,
                expectedGeneration: generation, expectedRevision: base, desiredRevision: rejected.revision, using: SHA256ContentDigester())
            guard case .rejected = try await database.handle.compareAndSetReference(.init(operationID: staleOperation, name: .main,
                expectedGeneration: generation, expectedRevision: base, desiredRevision: rejected.revision, requestDigest: staleDigest)) else {
                throw Failure.staleCASAccepted
            }
            #expect(try await database.handle.resolve(.named(.main)) == accepted.revision)
            #expect(try await database.read(base) == originalState)
            try fixture.originals()
            try #require(await database.provider.close() == .closed)

            // Qualification is obtained only after ordinary owners and all snapshots have closed.
            let (maintenanceRuntime, maintenanceHandle, collector) = try await database.maintenance()
            do {
                let rejectedCollection = try collection(rejected.revision, operation: "collect-rejected", database: database)
                let budget = try DesignRevisionCollectionBudget()
                do {
                    _ = try await collector.collectRevisions(rejectedCollection, budget: budget)
                    throw Failure.activeClaimCollected
                } catch DesignDatabaseError.revisionStillReachable(let revision, let rootKind) {
                    #expect(revision == rejected.revision && rootKind.hasPrefix("retention:"))
                }
                #expect(try await collector.revisionCollectionStatus(operation: rejectedCollection.operation,
                    requestDigest: rejectedCollection.requestDigest, budget: budget) == .notRecorded)
                let releaseOperation = try DesignDatabaseOperationID(rawValue: "release-rejected-claim")
                let releaseDigest = try DesignRevisionRetentionDigest.releasingRequest(operationID: releaseOperation,
                    claimID: rejectedClaim.claimID, expectedRevision: rejectedClaim.revision,
                    expectedGeneration: rejectedClaim.generation, using: SHA256ContentDigester())
                let release = DesignRevisionRetentionReleaseRequest(operationID: releaseOperation, claimID: rejectedClaim.claimID,
                    expectedRevision: rejectedClaim.revision, expectedGeneration: rejectedClaim.generation, requestDigest: releaseDigest)
                guard case .applied(let released) = try await maintenanceHandle.releaseRetention(release) else { throw Failure.releaseNotApplied }
                #expect(released.state == .released && released.revision == rejected.revision)
                #expect(released.generation == rejectedClaim.generation + 1)
                #expect(try await maintenanceHandle.releaseRetention(release) == .applied(released))
                guard case .collected(let collected) = try await collector.collectRevisions(rejectedCollection, budget: budget) else { throw Failure.collectionNotCompleted }
                #expect(collected.revisions == [rejected.revision])
                #expect(try await collector.revisionCollectionStatus(operation: rejectedCollection.operation,
                    requestDigest: rejectedCollection.requestDigest, budget: budget) == .collected(collected))
                await #expect(throws: DesignDatabaseError.revisionCollected(rejected.revision)) {
                    _ = try await maintenanceHandle.openSnapshot(at: rejected.revision)
                }
                let acceptedCollection = try collection(accepted.revision, operation: "collect-accepted", database: database)
                do {
                    _ = try await collector.collectRevisions(acceptedCollection, budget: budget)
                    throw Failure.acceptedRootCollected
                } catch DesignDatabaseError.revisionStillReachable(let revision, let rootKind) {
                    #expect(revision == accepted.revision && rootKind.hasPrefix("named-reference:"))
                }
                #expect(acceptedClaim.state == .active && acceptedClaim.revision == accepted.revision)
                let liveClaim = try await maintenanceHandle.retentionStatus(operation: acceptedClaim.operation,
                    requestDigest: DesignRevisionRetentionDigest.retainingRequest(operationID: acceptedClaim.operation.operationID,
                        claimID: acceptedClaim.claimID, revision: acceptedClaim.revision,
                        reason: DesignRevisionRetentionReason(rawValue: "human-review"), evidenceDigest: accepted.changeArtifact.reference.digest,
                        using: SHA256ContentDigester()))
                #expect(liveClaim == .applied(acceptedClaim))
                for revision in [base, accepted.revision] {
                    let snapshot = try await maintenanceHandle.openSnapshot(at: revision)
                    do {
                        #expect(snapshot.revision == revision)
                        let retained = try await PhysicalDesignDatabaseSnapshotReader().readState(from: snapshot, budget: .init())
                        #expect(retained.invalidation == nil)
                        #expect(retained.physical == (revision == base ? originalState : accepted.state))
                        try #require(await snapshot.close() == .closed)
                    } catch { _ = await snapshot.close(); throw error }
                }
                #expect(try await maintenanceHandle.resolve(.named(.main)) == accepted.revision)
                try fixture.originals()
                _ = try await fixture.store.verifiedData(for: rejectedSource.def)
                _ = try await fixture.store.verifiedData(for: acceptedSource.def)
                _ = try await fixture.store.verifiedData(for: rejectedVerification.1)
                _ = try await fixture.store.verifiedData(for: acceptedVerification.1)
                try #require(await maintenanceRuntime.close() == .closed)
            } catch { _ = await maintenanceRuntime.close(); throw error }
        } catch { _ = await database.provider.close(); throw error }
    }

    private struct Review: Sendable {
        let request: FlowCandidatePromotionRequest
        let decision: FlowCandidatePromotionDecision
        let authorizer: DefaultFlowCandidatePromotionAuthorizer
    }

    private func review(candidate: PhysicalCandidateDatabase.Candidate,
        verification: (XcircuiteVerificationDispatchResult, FlowArtifactBinding), verdict: FlowApprovalRecord.Verdict,
        base: DesignRevisionReference, generation: UInt64, fixture: PhysicalCandidateFixture) async throws -> Review {
        let diff = try #require(candidate.artifacts.revisionDiff)
        let approval = FlowApprovalRecord(runID: candidate.change.runID, stageID: "candidate-promotion-review", verdict: verdict,
            reviewer: "same-inverter-human", reviewerKind: .human,
            evidence: .init(plan: candidate.artifacts.commitExecution, stageResult: verification.1, designDiff: diff))
        let approvalEncoder = JSONEncoder()
        approvalEncoder.outputFormatting = [.sortedKeys]
        let bytes = try approvalEncoder.encode(approval)
        let descriptor = ArtifactDescriptor(role: .output, kind: .report, format: .json)
        let reference = try ArtifactReference(digest: SHA256ContentDigester().digest(data: bytes), byteCount: UInt64(bytes.count), descriptor: descriptor)
        let path = try ArtifactRelativePath(segments: [".xcircuite", "runs", candidate.change.runID, "approvals", "candidate-promotion-review.json"])
        let action = FlowRunActionRecord(actionID: "approval-" + reference.digest.hexadecimalValue, runID: candidate.change.runID,
            stageID: approval.stageID, actor: .init(kind: .human, identifier: approval.reviewer),
            actionKind: FlowRunReviewDecisionKind.approval.rawValue, status: .succeeded,
            inputs: [candidate.artifacts.commitExecution.reference, verification.1.reference, diff.reference], outputs: [reference],
            context: .init(reviewDecision: .init(kind: .approval, decision: verdict.rawValue,
                targetID: approval.stageID, targetPath: path.stringValue, reason: approval.note)), createdAt: approval.createdAt)
        let ledger = try await fixture.store.appendApprovalArtifact(content: bytes, logicalID: "approval-candidate-promotion-review",
            relativePath: path, descriptor: descriptor, producer: .init(kind: .tool, identifier: "same-inverter-human-review", version: "1"),
            approval: approval, action: action)
        let approvalArtifact = try #require(ledger.artifacts.first { $0.reference == reference })
        #expect(ledger.approvals.contains(approval))
        let request = FlowCandidatePromotionRequest(evidenceBinding: verification.0.evidenceBinding,
            evidenceBindingArtifact: verification.1, designDiffArtifact: diff, approvalArtifacts: [approvalArtifact],
            targetReferenceName: "main", expectedGeneration: generation, expectedRevision: base)
        let authorizer = DefaultFlowCandidatePromotionAuthorizer(reader: fixture.store,
            policy: try .init(policyID: "same-inverter-promotion", policyVersion: "1",
                requiredStageIDs: Set(["physical.review", "pex.extract", "timing.sta", "drc.native", "signoff.lvs"]), approvalStageID: approval.stageID))
        let decision = try await authorizer.decidePromotion(request)
        if decision.verdict == .rejected {
            try #require(ledger.runManifest.status.isTerminal)
            let decisionBytes = try PhysicalInverterCharacterizationFixture.encode(decision)
            let decisionReference = try ArtifactReference(digest: SHA256ContentDigester().digest(data: decisionBytes),
                byteCount: UInt64(decisionBytes.count), descriptor: descriptor)
            let logicalID = "candidate-promotion-decision-" + decisionReference.digest.hexadecimalValue
            let decisionAction = FlowRunActionRecord(actionID: logicalID, runID: decision.runID,
                actor: .init(kind: .system, identifier: "DesignFlowKernel"), actionKind: "candidate.promotion.decision", status: .succeeded,
                inputs: [request.evidenceBindingArtifact.reference, request.designDiffArtifact.reference] + request.approvalArtifacts.map(\.reference),
                outputs: [decisionReference], createdAt: decision.decidedAt)
            let updated = try await fixture.store.appendActionArtifact(content: decisionBytes, logicalID: logicalID,
                relativePath: ArtifactRelativePath(segments: [".xcircuite", "runs", decision.runID, "review", "promotion-policy", "decisions",
                    decisionReference.digest.hexadecimalValue + ".json"]), descriptor: descriptor,
                producer: .init(kind: .library, identifier: "DesignFlowKernel", version: decision.policyVersion), action: decisionAction)
            let decisionBinding = try #require(updated.artifacts.first { $0.logicalID == logicalID && $0.reference == decisionReference })
            #expect(try await fixture.store.readJSON(FlowCandidatePromotionDecision.self, from: decisionBinding) == decision)
            #expect(try await fixture.store.verifiedData(for: decisionBinding) == decisionBytes)
            #expect(updated.actions.contains(decisionAction))
            #expect(updated.runManifest.artifacts.contains(decisionBinding))
            #expect(updated.runManifest.status == ledger.runManifest.status)
            #expect(updated.runManifest.startedAt == ledger.runManifest.startedAt)
            #expect(updated.runManifest.finishedAt == ledger.runManifest.finishedAt)
        }
        return Review(request: request, decision: decision, authorizer: authorizer)
    }

    private func collection(_ revision: DesignRevisionReference, operation: String,
        database: PhysicalCandidateDatabase) throws -> DesignRevisionCollectionRequest {
        let operation = DesignDatabaseOperationReference(databaseID: database.handle.databaseID,
            authorizationSubjectScopeID: database.scope, operationID: try DesignDatabaseOperationID(rawValue: operation))
        let digest = try DesignRevisionCollectionDigest.request(operation: operation, revisions: [revision], using: SHA256ContentDigester())
        return try .init(operation: operation, revisions: [revision], requestDigest: digest)
    }

    private enum Failure: Error {
        case promotionNotApplied, staleCASAccepted, activeClaimCollected, acceptedRootCollected, releaseNotApplied, collectionNotCompleted
    }
}
