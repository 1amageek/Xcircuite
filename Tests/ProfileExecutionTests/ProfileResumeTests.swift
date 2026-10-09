import CircuiteFoundation
import CoreSpice
import DesignFlowKernel
import Foundation
import Testing
@testable import Xcircuite

@Suite(.timeLimit(.minutes(1)))
struct ProfileResumeTests {
    @Test func actualFactoryRuntimeRefusesDriftBeforeSuccessfulStageReuse() async throws {
        let fixture = try await ProfileFixture.make(); defer { fixture.remove() }
        let requestURL = try fixture.write(fixture.request())
        let pending = try fixture.write(fixture.request(expected: fixture.circuit.binding.reference.digest), name: "pending.json")
        let spec = XcircuiteFlowRuntimeSpec(executors: [
            .profileSimulation(.init(stageID: "simulation.profile", requestInput: .path(requestURL.path))),
            .profileSimulation(.init(stageID: "simulation.pending", requestInput: .path(pending.path)))])
        let encoded = try JSONEncoder().encode(spec)
        let decoded = try JSONDecoder().decode(XcircuiteFlowRuntimeSpec.self, from: encoded)
        #expect(decoded == spec && decoded.schemaVersion == 8)
        let runtime = try await decoded.makeRuntime(projectRoot: fixture.root)
        let request = FlowOperationRequest(workspaceID: fixture.context.workspaceID, runID: fixture.runID,
            intent: "Profile prepared execution", stages: [.init(stageID: "simulation.profile", displayName: "Profile simulation"),
                .init(stageID: "simulation.pending", displayName: "Pending configuration")], allowExistingRun: true)
        let result = try await runtime.run(request: request)
        #expect(result.status == .blocked && result.stages.first?.status == .succeeded)
        let resumed = try await runtime.resume(request: .init(workspaceID: request.workspaceID, runID: request.runID))
        #expect(resumed.result.status == .blocked && resumed.result.stages.first?.status == .succeeded)
        try Data("changed include bytes".utf8).write(to: fixture.root.appending(path: "model.sp"))
        await #expect(throws: (any Error).self) {
            _ = try await runtime.resume(request: .init(workspaceID: request.workspaceID, runID: request.runID))
        }
        let ledger = try await fixture.store.loadRunLedger(runID: fixture.runID)
        #expect(ledger.stages.first?.status == .succeeded)
    }
    @Test func freshReuseRefusesChangedConfigurationAndMissingRetainedArtifact() async throws {
        let fixture = try await ProfileFixture.make(); defer { fixture.remove() }
        let original = fixture.request(), url = try fixture.write(original)
        let stage = try await fixture.execute(original)
        #expect(stage.status == .succeeded)
        let verifier = ProfileSimulationFlowStageExecutor(stageID: "simulation.profile", requestInput: .path(url.path))
        try await verifier.verifyReuse(stage: stage, context: fixture.context, store: fixture.store)
        _ = try fixture.write(fixture.request(settings: .init(maximumMatrixDimension: 128)))
        await #expect(throws: ProfileExecutionError.self) {
            try await verifier.verifyReuse(stage: stage, context: fixture.context, store: fixture.store)
        }
        _ = try fixture.write(original)
        let retained = try #require(stage.artifacts.first { $0.logicalID == "profile-preparation" })
        try FileManager.default.removeItem(at: retained.localLocator().location.resolvedFileURL(relativeTo: fixture.root))
        await #expect(throws: (any Error).self) {
            try await verifier.verifyReuse(stage: stage, context: fixture.context, store: fixture.store)
        }
    }
    @Test func relocatedAvailabilityPreservesFreshSemanticPreparation() async throws {
        let fixture = try await ProfileFixture.make(); defer { fixture.remove() }
        let stage = try await fixture.execute(fixture.request())
        #expect(stage.status == .succeeded)
        let moved = fixture.root.appending(path: "moved")
        try FileManager.default.createDirectory(at: moved, withIntermediateDirectories: true)
        func relocate(_ input: FlowArtifactBinding) throws -> FlowArtifactBinding {
            let name = try input.requireLocalRelativePath().segments.last!
            try FileManager.default.copyItem(at: fixture.root.appending(path: name), to: moved.appending(path: name))
            return try .init(logicalID: input.logicalID, reference: input.reference,
                availability: .local(artifactID: input.reference.id, rootID: .init(rawValue: "xcircuite-project"),
                    relativePath: .init(segments: ["moved", name])), producer: input.producer)
        }
        let old = fixture.profile
        let profile = ProfileExecutionProfileRequest(definition: try relocate(old.definition), manifest: try relocate(old.manifest),
            sources: try old.sources.map { .init(key: $0.key, logicalRoute: $0.logicalRoute, binding: try relocate($0.binding)) },
            expectedProfileIdentity: old.expectedProfileIdentity, requirementIDs: old.requirementIDs, cornerIDs: old.cornerIDs,
            inspectionPolicyIdentity: old.inspectionPolicyIdentity, admissionBudget: old.admissionBudget,
            consumptionBudget: old.consumptionBudget, accessBudget: old.accessBudget)
        let request = ProfileSimulationRequest(profile: profile,
            circuit: .init(key: fixture.circuit.key, logicalRoute: fixture.circuit.logicalRoute, binding: try relocate(fixture.circuit.binding)),
            routes: fixture.request().routes, settings: .init())
        let url = try fixture.write(request)
        try await ProfileSimulationFlowStageExecutor(stageID: "simulation.profile", requestInput: .path(url.path))
            .verifyReuse(stage: stage, context: fixture.context, store: fixture.store)
    }

}
