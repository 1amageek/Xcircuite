import CircuiteFoundation
import CoreSpice
import DesignFlowKernel
import Foundation
import Synchronization
import Testing
@testable import Xcircuite

private final class DispatchSpy: SPICENativeExecuting {
    private let state = Mutex(0)
    var count: Int { state.withLock { $0 } }
    func execute(_ prepared: PreparedNativeSPICESimulation, cancellation: CancellationToken) async throws(SPICENativeExecutionError) -> SPICENativeSimulationOutput {
        state.withLock { $0 += 1 }
        return try await SPICENativeSimulation().execute(prepared, cancellation: cancellation)
    }
}
@Suite(.timeLimit(.minutes(1)))
struct ProfileSimulationTests {
    @Test func actualTransientInitialVoltageFullLineageAndReceipts() async throws {
        let fixture = try await ProfileFixture.make(); defer { fixture.remove() }
        let result = try await fixture.execute(fixture.request())
        #expect(result.status == .succeeded, "\(result.diagnostics)")
        let record = try await fixture.decode(ProfileExecutionRecord.self, stage: result, logicalID: "profile-execution-record")
        #expect(record.preparation.observation.sources.count == 2)
        #expect(record.preparation.observation.sources[1].parentOccurrenceID == 0)
        #expect(record.claim.entries.first?.externalParentReference == fixture.circuit.binding.reference)
        #expect(record.preparation.inputs == [fixture.circuit.binding.reference, fixture.profile.sources[0].binding.reference])
        let output = try await fixture.decode(ProfileSimulationOutput.self, stage: result, logicalID: "profile-simulation-result")
        #expect(output.completed && output.statistics.newtonIterations > 0)
        let stop = try #require(output.schedule.last)
        #expect(abs(stop - 100e-6) < 1e-18)
        #expect(output.models.first { $0.instanceName.lowercased() == "r1" }?.modelName?.lowercased() == "metal")
        let waveform = try #require(result.artifacts.first { $0.logicalID == "profile-simulation-waveform" })
        let csv = String(decoding: try await fixture.store.verifiedData(for: waveform), as: UTF8.self)
        let rows = csv.split(separator: "\n")
        #expect(rows.count > 2)
        #expect(Double(rows[1].split(separator: ",")[1]) == 2)
        #expect(record.preparationReference == record.claim.scopedClaim.domainEvidenceReference)
        #expect(result.artifacts.filter { record.preparation.inputs.contains($0.reference) }.allSatisfy { $0.role == .input })
    }
    @Test func runtimeResistanceRefusesUnadmittedBoundedTransformBeforeDispatch() async throws {
        let fixture = try await ProfileFixture.make(deck: "runtime profile boundary\n.include \"model.sp\"\nI1 0 out dc .00025\nR1 out 0 r=1000*(1+v(out))\n.op\n.end\n")
        defer { fixture.remove() }
        let spy = DispatchSpy()
        let stage = try await fixture.execute(fixture.request(), executing: spy)
        #expect(stage.status == .blocked)
        #expect(spy.count == 0)
        let failure = try await fixture.decode(ProfileExecutionFailure.self, stage: stage,
            logicalID: "profile-execution-failure")
        #expect(failure.phase == .preparation)
        #expect(failure.causes.last?.code == "SPICE_UNSUPPORTED_CAPABILITY")
        #expect(failure.causes.last?.context["capability"] == "Nonliteral bounded value")
        #expect(!stage.artifacts.contains { ["profile-simulation-waveform", "profile-simulation-result"].contains($0.logicalID) })
    }
    @Test func inheritedContextAndWrongConfigurationRefuseBeforeDispatch() async throws {
        let fixture = try await ProfileFixture.make(deck: "bad\n.param inherited=2\n.include \"model.sp\"\nV1 out 0 1\nR1 out 0 metal\n.op\n.end\n")
        defer { fixture.remove() }
        let spy = DispatchSpy()
        let blocked = try await fixture.execute(fixture.request(), executing: spy)
        #expect(blocked.status == .blocked && spy.count == 0)
        let other = try await ProfileFixture.make(runID: "config-run"); defer { other.remove() }
        let mismatch = try await other.execute(other.request(expected: other.circuit.binding.reference.digest), executing: spy)
        #expect(mismatch.status == .blocked && spy.count == 0)
    }
    @Test func actualOperatingPointAndStimulusSupplySweepDistinction() async throws {
        let deck = "sweep\n.include \"model.sp\"\nVDD supply 0 2\nVIN in 0 0\nR1 supply out metal\nR2 out in metal\n.dc VIN 0 2 1\n.temp 27\n.end\n"
        let fixture = try await ProfileFixture.make(deck: deck); defer { fixture.remove() }
        let settings = ProfileSPICESettings(supplies: [.init(sourceName: "vdd", positiveNode: 1, negativeNode: 0)],
            conditionPolicy: "requireExactReference", referenceTemperatureCelsius: 27, referenceSupplyVoltage: 2)
        let result = try await fixture.execute(fixture.request(settings: settings))
        #expect(result.status == .succeeded, "\(result.diagnostics)")
        let record = try await fixture.decode(ProfileExecutionRecord.self, stage: result, logicalID: "profile-execution-record")
        #expect(record.preparation.actualSchedule == [0, 1, 2])
        #expect(record.preparation.prescribedSupplies == [[2]])
        let output = try await fixture.decode(ProfileSimulationOutput.self, stage: result, logicalID: "profile-simulation-result")
        #expect(output.pointCount == 3 && output.schedule == [0, 1, 2])
        let op = try await ProfileFixture.make(deck: "op\n.include \"model.sp\"\nV1 out 0 2\nR1 out 0 metal\n.op\n.end\n")
        defer { op.remove() }
        let opResult = try await op.execute(op.request())
        #expect(opResult.status == .succeeded, "\(opResult.diagnostics)")
    }
    @Test func unsupportedPhysicsAndMissingExplicitRouteRefuseBeforeDispatch() async throws {
        let fixture = try await ProfileFixture.make(deck: "bad\n.include \"model.sp\"\nD1 out 0 metal\n.op\n.end\n")
        defer { fixture.remove() }
        let spy = DispatchSpy()
        let refused = try await fixture.execute(fixture.request(), executing: spy)
        #expect(refused.status == .blocked && spy.count == 0)
        let other = try await ProfileFixture.make(); defer { other.remove() }
        let request = ProfileSimulationRequest(profile: other.profile, circuit: other.circuit, routes: [], settings: .init())
        let missing = try await other.execute(request, executing: spy)
        #expect(missing.status == .blocked && spy.count == 0)
    }
    @Test func wrongActualLibrarySectionRefusesBeforeDispatch() async throws {
        let fixture = try await ProfileFixture.make(deck: "section\n.lib \"model.sp\" ss\nV1 out 0 1\nR1 out 0 metal\n.op\n.end\n",
            library: "* sections\n.lib tt\n.model metal R r=1k\n.endl tt\n.lib ss\n.model metal R r=2k\n.endl ss\n", selectedSection: "tt")
        defer { fixture.remove() }
        let request = ProfileSimulationRequest(profile: fixture.profile, circuit: fixture.circuit,
            routes: [.init(parentKey: "circuit", childKey: "model", literalRoute: "model.sp", kind: "externalLibrary", selectedSection: "ss")], settings: .init())
        let spy = DispatchSpy()
        let result = try await fixture.execute(request, executing: spy)
        #expect(result.status == .blocked && spy.count == 0)
    }

}
