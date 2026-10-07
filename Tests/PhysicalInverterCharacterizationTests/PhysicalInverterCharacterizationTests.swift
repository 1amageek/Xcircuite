import PhysicalInverterCharacterizationSupport
import PhysicalInverterTestSupport
import CoreSpice
import CoreSpiceIO
import Foundation
import Testing
import TimingCore

@Suite("Same-master analytical inverter characterization", .serialized, .timeLimit(.minutes(1)))
struct PhysicalInverterCharacterizationTests {
    typealias Fixture = PhysicalInverterCharacterizationFixture

    @Test("representative actual run reports finite budget consumption before the grid")
    func representativeRun() async throws {
        let root = try makeRoot("representative")
        defer { cleanup(root) }
        _ = try Fixture.implementationIdentity()
        _ = try PhysicalInverterMasterFixture.write(to: root)
        let run = try await Fixture.representative(masterRoot: root)
        #expect(run.statistics.acceptedSteps > 0)
        #expect(run.statistics.newtonIterations > 0)
        #expect(run.statistics.workUnits <= Fixture.Policy().limits.maximumWorkUnits)
        #expect(run.inputSlew > 0 && run.transition > 0 && run.delay.isFinite)
        try Fixture.encode(run).write(to: root.appending(path: "representative.json"), options: .atomic)
        print("Characterization representative: \(run.wallSeconds)s, \(run.statistics), delay=\(run.delay), retained=\(root.path)")
    }

    @Test("all eight actual runs retain matching same-cell tables and source evidence")
    func retainedGridMatchesActualCrossingsAndTables() async throws {
        let root = try makeRoot("grid")
        defer { cleanup(root) }
        let baseline = try PhysicalInverterMasterFixture.write(to: root)
        let output = root.appending(path: "characterization")
        let manifest = try await Fixture.characterize(masterRoot: root, baseline: baseline, destination: output,
            coreSpiceSourceRevision: Fixture.implementationIdentity())
        #expect(manifest.runs.count == 8)
        #expect(manifest.masterDigests == baseline.contentDigests)
        #expect(manifest.files["master.spice"] == baseline.contentDigests["master.spice"])
        let retained = try Fixture.validateRetained(at: output)
        #expect(retained.semanticDigest == manifest.semanticDigest)
        let library = try LibertyParser().parse(Data(contentsOf: output.appending(path: "INV.lib")))
        let cell = try library.cell(named: "INV")
        #expect(cell.pins.map(\.name).sorted() == ["in", "out"])
        let arc = try #require(cell.arcs(from: "in", to: "out").first)
        #expect(arc.sense == .negativeUnate)
        for run in manifest.runs {
            let waveform = try CSVWaveformReader().read(contentsOfFile: output.appending(path: "\(run.id).csv").path)
            let actual = try Fixture.measurements(waveform: waveform, edge: run.edge, policy: manifest.policy)
            #expect(abs(actual.inputCrossing - run.inputCrossing) <= 1e-18)
            #expect(abs(actual.outputCrossing - run.outputCrossing) <= 1e-18)
            #expect(abs(actual.inputSlew - run.inputSlew) <= 1e-18)
            #expect(abs(actual.transition - run.transition) <= 1e-18)
            #expect(run.delay == run.outputCrossing - run.inputCrossing)
            let delay = run.edge == .rising ? arc.delayFall : arc.delayRise
            let transition = run.edge == .rising ? arc.transitionFall : arc.transitionRise
            #expect(abs(delay.values[run.slewIndex][run.loadIndex] - run.delay) <= 1e-18)
            #expect(abs(transition.values[run.slewIndex][run.loadIndex] - run.transition) <= 1e-18)
            #expect(abs(delay.inputSlews[run.slewIndex] - run.inputSlew) <= 1e-18)
            #expect(abs(delay.outputLoads[run.loadIndex] - run.load) <= 1e-24)
        }
        let characterized = try LibertyParser().parseCharacterized(
            Data(contentsOf: output.appending(path: "INV.lib")), cellNames: ["INV"], propagationCellNames: ["INV"])
        #expect(try characterized.pinCapacitance(cell: "INV", pin: "in") == 0)
        #expect(try characterized.arcSense(cell: "INV", fromPin: "in", toPin: "out") == .negativeUnate)
        let minimumSlew = max(arc.delayRise.inputSlews[0], arc.delayFall.inputSlews[0])
        let maximumSlew = min(arc.delayRise.inputSlews[1], arc.delayFall.inputSlews[1])
        let nominalSlew = (minimumSlew + maximumSlew) / 2
        let nominalLoad = (manifest.policy.loads[0] + manifest.policy.loads[1]) / 2
        for edge in [TimingEdge.rise, .fall] {
            let sample = try characterized.evaluate(cell: "INV", fromPin: "in", toPin: "out",
                edge: edge, inputSlew: nominalSlew, outputLoad: nominalLoad)
            let delay = edge == .rise ? arc.delayRise : arc.delayFall
            let transition = edge == .rise ? arc.transitionRise : arc.transitionFall
            #expect(sample.delay == delay.lookup(inputSlew: nominalSlew, outputLoad: nominalLoad))
            #expect(sample.outputSlew == transition.lookup(inputSlew: nominalSlew, outputLoad: nominalLoad))
        }
        for edge in Fixture.Edge.allCases {
            let a = try #require(manifest.runs.first { $0.edge == edge && $0.slewIndex == 0 && $0.loadIndex == 0 })
            let load = try #require(manifest.runs.first { $0.edge == edge && $0.slewIndex == 0 && $0.loadIndex == 1 })
            let slew = try #require(manifest.runs.first { $0.edge == edge && $0.slewIndex == 1 && $0.loadIndex == 0 })
            #expect(abs(a.delay - load.delay) > manifest.policy.maxTimeStep)
            #expect(abs(a.delay - slew.delay) > manifest.policy.maxTimeStep)
        }
        print("Characterization grid preparation/solve/measurement (excluding serialization): \(manifest.runs.reduce(0) { $0 + $1.wallSeconds })s, retained=\(output.path)")
        // Mutating retained model bytes must invalidate the original manifest.
        let model = output.appending(path: "analytical-models.spice")
        let originalModel = try Data(contentsOf: model)
        try (originalModel + Data("\n* altered\n".utf8)).write(to: model)
        #expect(throws: Fixture.Failure.integrity("analytical-models.spice")) { _ = try Fixture.validateRetained(at: output) }
        try originalModel.write(to: model)
        // A changed table cannot masquerade as a result of these actual runs.
        let liberty = output.appending(path: "INV.lib")
        let originalLiberty = try Data(contentsOf: liberty)
        try (originalLiberty + Data("\n/* changed */\n".utf8)).write(to: liberty)
        #expect(throws: Fixture.Failure.integrity("table correspondence")) { _ = try Fixture.validateRetained(at: output) }
        try originalLiberty.write(to: liberty)
        _ = try Fixture.validateRetained(at: output)
        for (path, digest) in baseline.contentDigests {
            #expect(Fixture.digest(try Data(contentsOf: root.appending(path: path))) == digest)
        }
    }

    @Test("tiny work budget fails without publishing a completed library")
    func workExhaustionNeverPublishes() async throws {
        let root = try makeRoot("budget")
        defer { cleanup(root) }
        let baseline = try PhysicalInverterMasterFixture.write(to: root)
        var policy = Fixture.Policy()
        policy.limits.maximumWorkUnits = 1
        let output = root.appending(path: "characterization")
        await #expect(throws: TransientExecutionError.self) {
            _ = try await Fixture.characterize(masterRoot: root, baseline: baseline, destination: output,
                coreSpiceSourceRevision: Fixture.implementationIdentity(), policy: policy)
        }
        #expect(!FileManager.default.fileExists(atPath: output.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).allSatisfy { !$0.hasPrefix(".characterization-") })
    }

    @Test("cancellation before and during actual stepping cannot publish", arguments: [true, false])
    func cancellationNeverPublishes(before: Bool) async throws {
        let root = try makeRoot("cancel-\(before)")
        defer { cleanup(root) }
        let baseline = try PhysicalInverterMasterFixture.write(to: root)
        let token = CancellationToken()
        if before { token.cancel() }
        let output = root.appending(path: "characterization")
        do {
            _ = try await Fixture.characterize(masterRoot: root, baseline: baseline, destination: output,
                coreSpiceSourceRevision: Fixture.implementationIdentity(), cancellation: token,
                onStepAccepted: { _, _ in token.cancel() })
            Issue.record("Cancelled characterization unexpectedly succeeded")
        } catch AnalysisError.cancelled {
            // The exact cancellation outcome must survive the full execution path.
        } catch {
            Issue.record("Expected cancellation, received: \(error)")
        }
        #expect(!FileManager.default.fileExists(atPath: output.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).allSatisfy { !$0.hasPrefix(".characterization-") })
    }

    @Test("absent output crossing fails instead of returning a delay")
    func missingCrossingCannotProduceTiming() throws {
        let waveform = try WaveformData(validatingMetadata: SimulationMetadata(analysisType: .transient,
            pointCount: 2, variableCount: 2), sweepVariable: .time(), sweepValues: [0, 1e-9],
            variables: [VariableDescriptor(name: "V(in)", unit: .volt, type: .voltage, index: 0),
                        VariableDescriptor(name: "V(out)", unit: .volt, type: .voltage, index: 1)],
            realRowMajorData: [0, 0, 3.3, 0], pointCount: 2, variableCount: 2)
        #expect(throws: SPICEMeasurementError.self) {
            _ = try Fixture.measurements(waveform: waveform, edge: .rising, policy: Fixture.Policy())
        }
    }

    private func makeRoot(_ name: String) throws -> URL {
        let parent: URL
        if let path = ProcessInfo.processInfo.environment["LSI_CHARACTERIZATION_OUTPUT_ROOT"] {
            parent = URL(fileURLWithPath: path, isDirectory: true)
        } else {
            parent = FileManager.default.temporaryDirectory
        }
        let root = parent.appending(path: "inverter-characterization-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func cleanup(_ root: URL) {
        guard ProcessInfo.processInfo.environment["LSI_CHARACTERIZATION_OUTPUT_ROOT"] == nil else { return }
        do { try FileManager.default.removeItem(at: root) }
        catch { Issue.record("Failed to clean characterization fixture: \(error)") }
    }
}
