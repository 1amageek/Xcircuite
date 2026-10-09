import DesignFlowKernel
import Foundation
import STAEngine
import Synchronization
import Testing
import TimingCore
@testable import Xcircuite

private struct MutatingTimingExecution: STAPreparedExecuting {
    let root: URL
    let tamper: Bool
    func execute(_ prepared: PreparedSTAExecution) async throws(STAExecutionError) -> STAExecutionResult {
        do {
            for name in ["typical.lib", "slow.lib", "constraints.sdc", "design.json"] {
                try Data("changed after match".utf8).write(to: root.appending(path: name))
            }
            let output = try await NativeSTAEngine(workspaceRoot: root).execute(prepared)
            guard tamper else { return output }
            var payload = output.payload; payload.libraryConsumption = []
            return try .init(runID: output.runID, status: output.status, payload: payload, inputBindings: output.inputBindings,
                artifactBindings: output.artifactBindings, diagnostics: output.diagnostics, provenance: output.evidence.provenance)
        } catch let error as STAExecutionError { throw error }
        catch { throw .underlying(error) }
    }
}
@Suite(.timeLimit(.minutes(1)))
struct ProfileTimingTests {
    @Test func distinctCornerDelaysAndSameOwnerAfterFilesChange() async throws {
        let fixture = try await ProfileTimingFixture.make(); defer { fixture.remove() }
        let stage = try await fixture.execute(executing: MutatingTimingExecution(root: fixture.root, tamper: false))
        #expect(stage.status == .succeeded, "\(stage.diagnostics)")
        let binding = try #require(stage.artifacts.first { $0.logicalID == "profile-sta-result" })
        let result = try JSONDecoder().decode(STAExecutionResult.self, from: await fixture.store.verifiedData(for: binding))
        let slow = try #require(result.payload.endpoints.first { $0.cornerID == "slow" }?.dataArrival)
        let typical = try #require(result.payload.endpoints.first { $0.cornerID == "typical" }?.dataArrival)
        #expect(abs(slow - typical - 2e-9) < 1e-15)
        #expect(result.payload.libraryConsumption.count == 2)
        #expect(result.payload.libraryConsumption.allSatisfy { $0.cellNames == ["INV"] && $0.pinNames == ["INV.A", "INV.Y"] })
        let recordBinding = try #require(stage.artifacts.first { $0.logicalID == "profile-execution-record" })
        let record = try JSONDecoder().decode(ProfileExecutionRecord.self, from: await fixture.store.verifiedData(for: recordBinding))
        #expect(record.claim.scopedClaim.actualSources.count == 2 && record.preparation.observation.sources.count == 5)
        #expect(record.preparation.characterization.allSatisfy { !$0.selected })
        #expect(record.preparation.inputs == fixture.request.request.inputs)
        #expect(record.claim.scopedClaim.domainEvidenceReference == record.preparationReference)
    }
    @Test func tamperedActualConsumptionCannotPublishCompletedRecord() async throws {
        let fixture = try await ProfileTimingFixture.make(); defer { fixture.remove() }
        let result = try await fixture.execute(executing: MutatingTimingExecution(root: fixture.root, tamper: true))
        #expect(result.status == .failed)
        #expect(result.artifacts.contains { $0.logicalID == "profile-matched-inputs" })
        #expect(!result.artifacts.contains { $0.logicalID == "profile-execution-record" })
    }
}
