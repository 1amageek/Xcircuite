import DesignFlowKernel
import Foundation
import PhysicalInverterCharacterizationSupport
import STAEngine
import Testing
import TimingCore
import ToolQualification
import Xcircuite

@Suite("Original physical inverter electrical composition", .timeLimit(.minutes(2)))
struct PhysicalInverterElectricalFlowTests {
    @Test func actualFullMaskPEXToPublicSTA() async throws {
        let fixture = try PhysicalInverterElectricalFixture.write(name: "inverter-electrical-flow")
        defer { fixture.cleanup() }
        try PhysicalInverterElectricalVerifier.capture(fixture)
        let store = try await fixture.makeStore()
        let timing = try await PhysicalInverterTimingFixture.prepare(electrical: fixture, store: store)
        let pex = try await fixture.pexExecutor(store: store)
        let sta = try await timing.makeExecutor(electrical: fixture, store: store)
        let result = try await run(fixture: fixture, store: store, executors: [pex, sta],
            runID: "electrical-flow", stages: [
                .init(stageID: "pex.extract", displayName: "Extract original full-mask inverter"),
                .init(stageID: "timing.sta", displayName: "Analyze actual measured inverter with genuine SPEF")
            ])
        #expect(result.status == .succeeded, "\(result.stages.map(\.diagnostics))")
        let pexStage = try #require(result.stages.first { $0.stageID == "pex.extract" })
        let pexEvidence = try await PhysicalInverterElectricalVerifier.pex(pexStage, fixture: fixture, store: store)
        let timingStage = try #require(result.stages.first { $0.stageID == "timing.sta" })
        try await PhysicalInverterElectricalVerifier.sta(timingStage, pex: pexEvidence, timing: timing, store: store)
        let ledger = try await store.loadRunLedger(runID: "electrical-flow")
        #expect(ledger.stages == result.stages)
        for stage in ledger.stages {
            for binding in stage.artifacts { _ = try await store.verifiedData(for: binding) }
        }
        try fixture.verifyOriginals()
    }

    @Test func rejectsUnrequestedSTACornerBeforeExtraction() async throws {
        let fixture = try PhysicalInverterElectricalFixture.write(name: "inverter-corner-refusal")
        defer { fixture.cleanup() }
        let store = try await fixture.makeStore()
        let executor = try await fixture.pexExecutor(store: store, timingCorner: "unrequested")
        let result = try await run(fixture: fixture, store: store, executors: [executor],
            runID: "corner-refusal", stages: [.init(stageID: "pex.extract", displayName: "Reject missing corner")])
        let stage = try #require(result.stages.first)
        #expect(result.status == .failed && stage.status == .failed)
        #expect(stage.diagnostics.contains { $0.code == "PEX_STA_CORNER_INVALID" })
        #expect(stage.artifacts.isEmpty)
        #expect(!stage.gates.contains { $0.status == .passed })
        let raw = fixture.root.appending(path: ".xcircuite/runs/corner-refusal/stages/pex.extract/raw")
        #expect(!FileManager.default.fileExists(atPath: raw.path(percentEncoded: false)))
        try fixture.verifyOriginals()
    }

    @Test func rejectsAlteredCalibrationInput() async throws {
        let fixture = try PhysicalInverterElectricalFixture.write(name: "inverter-calibration-refusal")
        defer { fixture.cleanup() }
        let store = try await fixture.makeStore()
        let executor = try await fixture.pexExecutor(store: store)
        let calibration = fixture.nativeReference.calibrations[0]
        var changed = try Data(contentsOf: calibration.url)
        changed[0] = changed[0] ^ 1
        try changed.write(to: calibration.url, options: .atomic)
        let result = try await run(fixture: fixture, store: store, executors: [executor],
            runID: "calibration-refusal", stages: [.init(stageID: "pex.extract", displayName: "Reject changed calibration")])
        #expect(result.status == .failed)
        let stage = try #require(result.stages.first)
        #expect(stage.status == .failed)
        #expect(stage.diagnostics.contains { $0.code == "PEX_INPUT_INVALID" && $0.message.contains("identity") },
            "\(stage.diagnostics)")
        #expect(!stage.artifacts.contains { $0.logicalID == "pex-request" || $0.logicalID == "pex-run-result" })
        #expect(!stage.gates.contains { $0.status == .passed })
        let ledger = try await store.loadRunLedger(runID: "calibration-refusal")
        #expect(ledger.stages.first?.diagnostics == stage.diagnostics)
        try fixture.verifyOriginals()
    }

    @Test func rejectsOperatingPointOutsideMeasuredGrid() async throws {
        let fixture = try PhysicalInverterElectricalFixture.write(name: "inverter-grid-refusal")
        defer { fixture.cleanup() }
        let store = try await fixture.makeStore()
        let timing = try await PhysicalInverterTimingFixture.prepare(electrical: fixture, store: store)
        let requested = timing.maximumMeasuredLoad * 2
        do {
            try timing.checkOperatingPoint(load: requested)
            Issue.record("A load outside the actual measured grid produced a checked timing value")
        } catch let error as TimingCharacterizationError {
            guard case .inputOutOfRange(let axis, let value, let minimum, let maximum) = error else {
                Issue.record("Unexpected characterization refusal: \(error)"); return
            }
            #expect(axis == "outputLoad" && value == requested)
            #expect(minimum == 50e-15 && maximum == timing.maximumMeasuredLoad)
            #expect(value > maximum)
        }
        #expect(!FileManager.default.fileExists(atPath: fixture.root.appending(path: ".xcircuite/runs/electrical-flow").path))
        try fixture.verifyOriginals()
    }

    private func run(fixture: PhysicalInverterElectricalFixture, store: XcircuiteWorkspaceStore,
        executors: [any FlowStageExecutor], runID: String, stages: [FlowStageDefinition]) async throws -> FlowRunResult {
        let runtime = try XcircuiteFlowRuntime(toolRegistry: ToolRegistry(), healthResults: [:],
            executors: executors, workspaceStore: store)
        let manifest = try await store.loadManifest()
        return try await runtime.run(request: .init(workspaceID: FlowWorkspaceID(rawValue: manifest.identity.projectID),
            runID: runID, intent: "Verify original nonproduction inverter electrical evidence", stages: stages))
    }
}
