import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import Testing
@testable import Xcircuite

@Suite("Authenticated host release facts", .timeLimit(.minutes(5)))
struct XcircuiteReleaseExactFactsTests {
    @Test
    func exactCandidateGraphAndCurrentClaimComeFromTheDatabase() async throws {
        let fixture = try await PhysicalCandidateFixture.write()
        defer { fixture.cleanup() }
        let database = try await PhysicalCandidateDatabase.create(fixture: fixture)
        do {
            let base = try await database.seed()
            let produced = try await fixture.produce(name: "release-facts", base: nil, delta: 0)
            let executor: XcircuiteFlowStageExecutorSpec = .physicalDesign(.init(
                stageID: "physical.global-route", requestInput: .artifact(produced.request), allowedStages: [.globalRouting]))
            let registry = try XcircuiteOperationRegistry(stageThenImportRegistrations:
                XcircuiteStageImportRegistrations.make(executors: [executor], inputReader: fixture.store))
            let candidate = try await database.importCandidate(produced, base: base.revision,
                name: "release-facts", registry: registry)
            let retained = try await database.retainWithRequest(candidate)
            let requestBytes = try JSONEncoder().encode(retained.request)
            let requestArtifact = try await fixture.store.persistArtifact(content: requestBytes,
                logicalID: "database-retention-request",
                relativePath: ArtifactRelativePath(segments: [".xcircuite", "runs", candidate.change.runID,
                    "release", "retention-request.json"]),
                descriptor: .init(role: .input, kind: .request, format: .json),
                runID: candidate.change.runID, producer: nil, mode: .immutable)
            #expect(try await fixture.store.loadArtifactContent(for: requestArtifact) == requestBytes)
            #expect(try await fixture.store.readJSON(DesignRevisionRetentionRequest.self,
                from: requestArtifact) == retained.request)

            let mountID = candidate.change.editScope.targetMountID
            let profileID = try XcircuiteDatabaseProviderProfileID(rawValue: "release-facts-local")
            let alias = try XcircuiteDatabaseMountAlias(rawValue: "physical")
            let mount = try XcircuiteDesignDatabaseMount(mountID: mountID, alias: alias,
                providerProfileID: profileID,
                availabilityReference: .init(namespace: database.locator.namespace, segments: database.locator.segments),
                expectedDatabaseID: database.handle.databaseID,
                requestedAuthorization: database.handle.authorizationGrants,
                requiredFeatureCapabilities: [], necessity: .required, cachePolicy: .providerOnly)
            let session = XcircuiteWorkspaceSession(mountResolutions: [.mounted(.init(
                mountID: mountID, alias: alias, databaseID: database.handle.databaseID, exactMainRevision: base.revision))],
                mounts: [mount], providerOrder: [profileID], providers: [profileID: database.provider],
                handles: [mountID: database.handle], artifactBindings: [], artifactAccessor: nil,
                retentionVerifier: nil, interfaceVerifier: nil)
            var openedReader: XcircuiteReleaseExactFactsReader?
            do {
                let reader = try await XcircuiteReleaseExactFactsReader.open(runID: candidate.change.runID,
                    rootCommit: candidate.artifacts.commitExecution, workspaceStore: fixture.store,
                    workspaceSession: session, budget: .init())
                openedReader = reader
                let graph = try await reader.readGraph()
                #expect(graph.rootRevision == candidate.revision)
                #expect(graph.rootRevision != base.revision)
                #expect(try await database.handle.resolve(.named(.main)) == base.revision)
                #expect(graph.databaseRevisions.count == 1)
                #expect(graph.databaseRevisions.first?.revision == candidate.revision)
                #expect(graph.databaseRevisions.first?.databaseRole == "design")
                #expect(graph.retainedEvidence.contains(candidate.artifacts.commitExecution.reference))
                #expect(graph.observationCompletedAt >= graph.observationStartedAt)
                let snapshot = try await database.handle.openSnapshot(at: candidate.revision)
                do {
                    #expect(try DesignSemanticDependencyGraphDigest.root(graph.dependencyIdentity,
                        using: SHA256ContentDigester()) == snapshot.semanticDependencyGraphDigest)
                    try #require(await snapshot.close() == .closed)
                } catch { _ = await snapshot.close(); throw error }

                let active = try await reader.readRetention(for: retained.receipt)
                #expect(active.retainedRequest == retained.request)
                #expect(active.operationStatus == .applied(retained.receipt))
                let activeClaim = try #require(active.currentClaim)
                #expect(activeClaim.state == .active)
                #expect(activeClaim.revision == candidate.revision)
                #expect(activeClaim.ownerSubjectScopeID == database.scope)
                #expect(activeClaim.generation == retained.receipt.generation)
                #expect(activeClaim.reason == retained.request.reason)
                #expect(activeClaim.evidenceDigest == retained.request.evidenceDigest)

                guard case .committed(let committed) = candidate.execution.commitExecution.commitResult else {
                    throw PhysicalCandidateDatabase.Failure.commitRefused("The release candidate was not committed.")
                }
                let negativeProducer = try ProducerIdentity(kind: .engine,
                    identifier: "release-facts-negative-fixture", version: "1")
                let malformedSignoff = try await fixture.store.persistArtifact(content: Data("{}".utf8),
                    logicalID: "negative-signoff-bundle",
                    relativePath: ArtifactRelativePath(segments: [".xcircuite", "runs", candidate.change.runID,
                        "release", "negative-signoff.json"]),
                    descriptor: .init(role: .output, kind: .release, format: .json),
                    runID: candidate.change.runID, producer: negativeProducer, mode: .immutable)
                let reviewedData = try JSONEncoder().encode(FlowStageResult(
                    stageID: "release.authorization", status: .succeeded, artifacts: [malformedSignoff]))
                let reviewedArtifact = try await fixture.store.persistArtifact(content: reviewedData,
                    logicalID: "negative-release-reviewed-stage-result",
                    relativePath: ArtifactRelativePath(segments: [".xcircuite", "runs", candidate.change.runID,
                        "release", "negative-reviewed-stage.json"]),
                    descriptor: .init(role: .output, kind: .report, format: .json),
                    runID: candidate.change.runID, producer: negativeProducer, mode: .immutable)
                let manualApproval = FlowApprovalRecord(runID: candidate.change.runID,
                    stageID: "release.authorization", verdict: .approved, reviewer: "negative-fixture-reviewer",
                    reviewerKind: .human,
                    evidence: .init(plan: candidate.artifacts.commitExecution, stageResult: reviewedArtifact))
                let approvalArtifact = try await fixture.store.persistArtifact(
                    content: JSONEncoder().encode(manualApproval), logicalID: "negative-manual-release-approval",
                    relativePath: ArtifactRelativePath(segments: [".xcircuite", "runs", candidate.change.runID,
                        "release", "negative-manual-approval.json"]),
                    descriptor: .init(role: .output, kind: .report, format: .json),
                    runID: candidate.change.runID, producer: nil, mode: .immutable)
                let negativeBindings = [malformedSignoff, candidate.artifacts.commitExecution,
                    reviewedArtifact, approvalArtifact, requestArtifact]
                let negativeIDs = Array(Set(negativeBindings.map(\.reference.id)
                    + graph.retainedEvidence.map(\.id)))
                let authorizer = try ReleaseAuthorizationFlowStageExecutor.makeDefaultAuthorizer(
                    projectRoot: fixture.root, exactFactsReader: reader,
                    observationPolicy: .init(maximumObservationAgeSeconds: 60))
                func authorizeNegativeFixture(expectingInvalidFacts: Bool) async throws {
                    let result = try await authorizer.execute(.init(rootRevision: graph.rootRevision,
                        runID: candidate.change.runID, stageID: manualApproval.stageID,
                        signoffBundle: .init(artifact: malformedSignoff.releaseBinding(),
                            designDigest: committed.stateDigest.hexadecimalValue,
                            pdkDigest: fixture.timing.pdk.reference.digest.hexadecimalValue),
                        exactReleaseBundle: .init(rootRevision: graph.rootRevision,
                            databaseRevisions: graph.databaseRevisions,
                            semanticDependencyGraphDigest: DesignSemanticDependencyGraphDigest.root(
                                graph.dependencyIdentity, using: SHA256ContentDigester()),
                            contentIdentities: negativeIDs, approvalContentIdentities: [approvalArtifact.reference.id],
                            qualificationContentIdentities: [], retentionReceipts: [retained.receipt]),
                        approval: manualApproval, approvalArtifacts: [approvalArtifact],
                        qualificationRecordArtifacts: [], artifactBindings: negativeBindings.map { try $0.releaseBinding() },
                        toolTrustDecisions: [], toolQualificationRequests: [], requiredToolIDs: [],
                        evaluatedAt: Date(), projectRoot: fixture.root.path))
                    #expect(result.status == .blocked)
                    #expect(result.diagnostics.contains { $0.code.rawValue == "RELEASE_EXACT_FACTS_INVALID" }
                        == expectingInvalidFacts)
                    #expect(result.diagnostics.contains { $0.code.rawValue == "RELEASE_APPROVAL_AUTHENTICATION_FAILED" })
                    #expect(result.diagnostics.contains { $0.code.rawValue == "RELEASE_EXACT_BUNDLE_INVALID" })
                    #expect(result.diagnostics.contains { $0.code.rawValue == "RELEASE_BUNDLE_READ_FAILED" })
                    #expect(result.evidence.provenance.producer.identifier == "native.release.authorization")
                }
                try await authorizeNegativeFixture(expectingInvalidFacts: false)

                let releaseOperation = try DesignDatabaseOperationID(rawValue: "release-exact-facts-claim")
                let releaseDigest = try DesignRevisionRetentionDigest.releasingRequest(operationID: releaseOperation,
                    claimID: activeClaim.claimID, expectedRevision: activeClaim.revision,
                    expectedGeneration: activeClaim.generation, using: SHA256ContentDigester())
                let release = DesignRevisionRetentionReleaseRequest(operationID: releaseOperation,
                    claimID: activeClaim.claimID, expectedRevision: activeClaim.revision,
                    expectedGeneration: activeClaim.generation, requestDigest: releaseDigest)
                guard case .applied(let releaseReceipt) = try await database.handle.releaseRetention(release) else {
                    throw PhysicalCandidateDatabase.Failure.retentionRefused
                }
                let released = try await reader.readRetention(for: retained.receipt)
                #expect(released.retainedRequest == retained.request)
                #expect(released.operationStatus == active.operationStatus)
                #expect(released.operationStatus == .applied(retained.receipt))
                let releasedClaim = try #require(released.currentClaim)
                #expect(releasedClaim.state == .released)
                #expect(releasedClaim.revision == candidate.revision)
                #expect(releasedClaim.generation == activeClaim.generation + 1)
                #expect(releasedClaim.generation == releaseReceipt.generation)
                #expect(releasedClaim.ownerSubjectScopeID == activeClaim.ownerSubjectScopeID)
                #expect(releasedClaim.reason == activeClaim.reason)
                #expect(releasedClaim.evidenceDigest == activeClaim.evidenceDigest)
                #expect(released.observedAt >= active.observedAt)
                try await authorizeNegativeFixture(expectingInvalidFacts: true)
                let finalGraph = try await reader.readGraph()
                #expect(finalGraph.rootRevision == graph.rootRevision)
                #expect(finalGraph.dependencyIdentity == graph.dependencyIdentity)
                #expect(finalGraph.databaseRevisions == graph.databaseRevisions)
                try fixture.originals()
                try #require(await reader.close() == .closed)
                #expect(await session.shutdown() == .alreadyClosed)
                await #expect(throws: XcircuiteRuntimeError.self) {
                    try await reader.readGraph()
                }
                await #expect(throws: XcircuiteWorkspaceRuntimeError.sessionClosed) {
                    try await session.handle(for: mountID)
                }
                #expect(await database.provider.close() == .alreadyClosed)
            } catch {
                if let openedReader { _ = await openedReader.close() }
                else { _ = await session.shutdown() }
                throw error
            }
        } catch { _ = await database.provider.close(); throw error }
    }
}
