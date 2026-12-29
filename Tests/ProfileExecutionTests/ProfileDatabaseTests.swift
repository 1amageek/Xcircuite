import CircuiteFoundation
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import PDKProfileAdmission
import PDKSourceCapture
import Testing
import XcircuiteFlowCLISupport
@testable import Xcircuite

@Suite(.timeLimit(.minutes(2)))
struct ProfileDatabaseTests {
    @Test func registeredCandidateColdReopenAndAuthenticatedExecutionRefuseWrongScope() async throws {
        let db = try await ProfileDatabaseFixture.make(); defer { db.fixture.remove() }
        let profile = try await db.register()
        let timestamp = Date()
        let manifest = try FlowRunManifest(runID: db.fixture.runID, status: .created,
            actor: .init(kind: .system, identifier: "profile-database-fixture"), createdAt: timestamp, updatedAt: timestamp)
        try await db.fixture.store.saveRunLedger(.init(runID: db.fixture.runID, runManifest: manifest, stages: []))
        let session = try await db.open()
        do {
            let noRead = ProfileDatabaseHost(root: db.fixture.root, profileID: db.host.profileID, allowRead: false)
            await #expect(throws: XcircuiteWorkspaceRuntimeError.self) {
                _ = try await noRead.openWorkspace(projectRoot: db.fixture.root, manifest: db.fixture.store.loadManifest())
            }
            let request = db.request(profile)
            let url = try db.fixture.write(request)
            let executor = ProfileSimulationFlowStageExecutor(stageID: "simulation.profile", requestInput: .path(url.path),
                workspaceSession: session)
            let result = try await executor.execute(stage: .init(stageID: "simulation.profile", displayName: "Canonical profile"),
                context: db.fixture.context)
            #expect(result.status == .succeeded)
            let record = try await db.fixture.decode(ProfileExecutionRecord.self, stage: result, logicalID: "profile-execution-record")
            #expect(record.preparation.profileIdentity == profile.expectedProfileIdentity)
            let scope = try #require(profile.database)
            for wrong in [
                ProfileExecutionProfileRequest.DatabaseScope(mountID: scope.mountID, databaseID: try .init(high: 561, low: 99),
                    revision: scope.revision, facetRootDigest: scope.facetRootDigest, dependencyLockDigest: scope.dependencyLockDigest),
                ProfileExecutionProfileRequest.DatabaseScope(mountID: scope.mountID, databaseID: scope.databaseID,
                    revision: db.genesis, facetRootDigest: scope.facetRootDigest, dependencyLockDigest: scope.dependencyLockDigest),
                .init(mountID: scope.mountID, databaseID: scope.databaseID, revision: scope.revision,
                    facetRootDigest: db.fixture.circuit.binding.reference.digest, dependencyLockDigest: scope.dependencyLockDigest),
                .init(mountID: scope.mountID, databaseID: scope.databaseID, revision: scope.revision,
                    facetRootDigest: scope.facetRootDigest, dependencyLockDigest: db.fixture.circuit.binding.reference.digest),
            ] {
                let bad = try db.fixture.write(db.request(db.profile(wrong)), name: "wrong.json")
                let spy = ProfileDatabaseDispatchSpy()
                let refused = try await ProfileSimulationFlowStageExecutor(stageID: "simulation.wrong", requestInput: .path(bad.path),
                    workspaceSession: session, executing: spy).execute(stage: .init(stageID: "simulation.wrong", displayName: "Wrong scope"),
                    context: db.fixture.context)
                #expect(refused.status == .blocked && spy.count == 0)
            }
            let spy = ProfileDatabaseDispatchSpy()
            let unauthorized = try await ProfileSimulationFlowStageExecutor(stageID: "simulation.no-authority", requestInput: .path(url.path),
                executing: spy).execute(stage: .init(stageID: "simulation.no-authority", displayName: "No authority"), context: db.fixture.context)
            #expect(unauthorized.status == .blocked && spy.count == 0)
            #expect(await session.shutdown() == .closed)
        } catch { #expect(await session.shutdown() == .closed); throw error }
    }

    @Test func compilerRequiresFreshAdmissionAndExplicitSourceRootAuthority() async throws {
        let db = try await ProfileDatabaseFixture.make(); defer { db.fixture.remove() }
        let session = try await db.open()
        do {
            let handle = try await session.handle(for: db.mount.mountID)
            let snapshot = try await handle.openSnapshot(at: db.genesis)
            do {
                let (registry, plan) = try db.registrationPlan(snapshot: snapshot, reader: ProfileAuthoritylessReader(bytes: Array(JSONEncoder().encode(ProfileRegistrationRequest(profile: db.fixture.profile)))))
                let mutation = try #require(registry.mutationRegistration(for: plan.operationKey))
                let request = XcircuiteMutationPlanCompilationRequest(editScope: plan.editScope,
                    mutationInputArtifact: plan.mutationInputArtifact, inputSchemaID: plan.inputSchemaID,
                    designSchemaBundleDigest: snapshot.designSchemaBundleDigest)
                await #expect(throws: ProfileExecutionError.authorityUnavailable) {
                    _ = try await mutation.compiler.compileMutationPlan(request, baseSnapshot: .init(snapshot))
                }
                let (authorized, actualPlan) = try db.registrationPlan(snapshot: snapshot, reader: db.fixture.store)
                let actual = try #require(authorized.mutationRegistration(for: actualPlan.operationKey))
                try Data(".model metal R r=2k\n".utf8).write(to: db.fixture.root.appending(path: "model.sp"))
                do {
                    _ = try await actual.compiler.compileMutationPlan(request, baseSnapshot: .init(snapshot))
                    Issue.record("Changed source was accepted by the canonical profile compiler.")
                } catch let error as PDKProfileAdmissionError {
                    guard case .source(let source) = error.underlyingReason else { throw error }
                    #expect(source.classification == .byteCountMismatch || source.classification == .digestMismatch)
                }
                #expect(try await handle.resolve(.named(.main)) == db.genesis)
                #expect(await snapshot.close() == .closed)
            } catch { #expect(await snapshot.close() == .closed); throw error }
            #expect(await session.shutdown() == .closed)
        } catch { #expect(await session.shutdown() == .closed); throw error }
    }

    @Test func databaseContextCLIApprovesHeldResultAndFreshResumeRefusesDrift() async throws {
        let db = try await ProfileDatabaseFixture.make(); defer { db.fixture.remove() }
        let profile = try await db.register()
        let request = db.request(profile), input = try db.fixture.write(request)
        let pending = try db.fixture.write(ProfileSimulationRequest(profile: profile, circuit: request.circuit,
            routes: request.routes, settings: request.settings, expectedConfigurationIdentity: request.circuit.binding.reference.digest),
            name: "pending.json")
        let runtime = XcircuiteFlowRuntimeSpec(executors: [
            .profileSimulation(.init(stageID: "simulation.profile", requestInput: .path(input.path))),
            .profileSimulation(.init(stageID: "simulation.pending", requestInput: .path(pending.path)))])
        let run = XcircuiteFlowRunSpec(runID: db.fixture.runID, intent: "Canonical profile human gate", stages: [
            .init(stageID: "simulation.profile", displayName: "Canonical profile", requiresApproval: true),
            .init(stageID: "simulation.pending", displayName: "Pending configuration")])
        let runtimeURL = try db.fixture.write(runtime, name: "runtime.json"), runURL = try db.fixture.write(run, name: "run.json")
        let context = XcircuiteFlowCLIExecutionContext(databaseHost: db.host)
        let output = try await XcircuiteFlowCLICommand.run(arguments: ["run", "--project-root", db.fixture.root.path,
            "--runtime-config", runtimeURL.path, "--run-spec", runURL.path], context: context)
        let result = try JSONDecoder().decode(FlowRunResult.self, from: Data(output.utf8))
        #expect(result.status == .blocked && result.stages.first?.status == .blocked, "\(output)")
        _ = try await XcircuiteFlowCLICommand.run(arguments: ["approve-gate", "--project-root", db.fixture.root.path,
            "--run-id", db.fixture.runID, "--stage-id", "simulation.profile", "--verdict", "approved",
            "--reviewer", "fixture-human", "--reviewer-kind", "human"], context: context)
        let resumeArguments = ["resume-run", "--project-root", db.fixture.root.path, "--runtime-config", runtimeURL.path,
            "--run-id", db.fixture.runID]
        let modelURL = db.fixture.root.appending(path: "model.sp"), originalBytes = try Data(contentsOf: modelURL)
        try Data(".model metal R r=2k\n".utf8).write(to: modelURL)
        await #expect(throws: (any Error).self) {
            _ = try await XcircuiteFlowCLICommand.run(arguments: resumeArguments, context: context)
        }
        try originalBytes.write(to: modelURL)
        let resumed = try await XcircuiteFlowCLICommand.run(arguments: resumeArguments, context: context)
        let resume = try JSONDecoder().decode(FlowRunResumeResult.self, from: Data(resumed.utf8))
        #expect(resume.result.status == .blocked && resume.result.stages.first?.status == .succeeded, "\(resumed)")
        try Data(".model metal R r=3k\n".utf8).write(to: modelURL)
        await #expect(throws: (any Error).self) {
            _ = try await XcircuiteFlowCLICommand.run(arguments: resumeArguments, context: context)
        }
    }
}
