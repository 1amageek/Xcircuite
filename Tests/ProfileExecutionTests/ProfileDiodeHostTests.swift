import CoreSpice
import CoreSpiceIO
import CoreSpiceDiodeContracts
import CoreSpiceEvaluationContracts
import Foundation
import Testing
@testable import Xcircuite

@Suite(.timeLimit(.minutes(1)))
struct ProfileDiodeHostTests {
    @Test func settingsRetainExactCallerPolicy() throws {
        let settings = ProfileSPICESettings(diodeInputProfile: "genericDiodeV1",
            maximumDiodeRetainedBytes: 8192, maximumDiodeTemporaryBytes: 4096,
            maximumDiodeWorkUnits: 12345, diodeAnalysisCapabilities: 5,
            defaultNominalTemperatureCelsius: 22, ambientTemperatureOverrideCelsius: 40,
            nominalTemperatureOverrideCelsius: 25)
        let replay = try JSONDecoder().decode(ProfileSPICESettings.self, from: JSONEncoder().encode(settings))
        #expect(replay == settings)
        #expect(try replay.diodeProfile() == .genericDiodeV1)
        let policy = try replay.temperaturePolicy()
        #expect(policy.ambientOverride?.value == 313.15)
        #expect(policy.nominalOverride?.value == 298.15)
        #expect(throws: ProfileExecutionError.invalidRequest("diode input profile")) {
            try ProfileSPICESettings(diodeInputProfile: "unrecognized").diodeProfile()
        }
    }

    @Test func selectedDiodeSourceAndPolicyReachSameOwnerAndReplayIdentity() async throws {
        let fixture = try await diodeFixture()
        defer { fixture.remove() }
        let settings = ProfileSPICESettings(diodeAnalysisCapabilities: DiodeAnalysisCapabilities.dc.rawValue,
            ambientTemperatureOverrideCelsius: 35)
        let preparer = ProfileSPICEPreparation(projectRoot: fixture.root, workspaceSession: nil,
            preparing: SPICESimulationPreparer(), nativePreparing: SPICENativeSimulation())
        let prepared = try await preparer.prepare(fixture.request(settings: settings), stageID: "diode-owner")
        defer { prepared.resources.close() }
        let receipt = try #require(prepared.record.diodePreparationReceipts.first)
        #expect(receipt.identity.resolved.profile == .genericDiodeV1)
        #expect(receipt.identity.analyses == .dc)
        #expect(receipt.identity.effectiveTemperature.value == 308.15)
        #expect(prepared.observation.mappings.map(\.name) == ["process"])
        #expect(prepared.observation.mappings.first?.occurrenceID == 1)
        let output = try await SPICENativeSimulation().execute(try prepared.domain.take(), cancellation: .init())
        #expect(output.waveform.pointCount == 3 && output.statistics.newtonIterations > 0)
        #expect(output.waveform.sweepValues == [0, 0.1, 0.2])
        #expect(output.sourceInputIdentity == prepared.record.input.sourceInputIdentity)
        #expect(output.configurationIdentity == prepared.record.configurationIdentity)
        #expect(output.executedModels.count == prepared.record.input.circuit.instances.count)
        #expect(output.executedModels.allSatisfy { $0.completedPointCount == output.waveform.pointCount })
        #expect(output.executedModels.first { $0.instanceName.lowercased() == "d1" }?.diodePreparation?.identity == receipt.identity)
        let replay = try await preparer.prepare(fixture.request(settings: settings), stageID: "diode-owner")
        defer { replay.resources.close() }
        #expect(replay.record.configurationIdentity == prepared.record.configurationIdentity)
        let changed = try await preparer.prepare(fixture.request(settings: .init(
            diodeAnalysisCapabilities: DiodeAnalysisCapabilities.all.rawValue,
            ambientTemperatureOverrideCelsius: 35)), stageID: "diode-owner")
        defer { changed.resources.close() }
        #expect(changed.record.configurationIdentity != prepared.record.configurationIdentity)
    }

    @Test func completedProfilePersistsActualDiodeModelOrigin() async throws {
        let fixture = try await diodeFixture()
        defer { fixture.remove() }
        let stage = try await fixture.execute(fixture.request())
        #expect(stage.status == .succeeded, "\(stage.diagnostics)")
        let output = try await fixture.decode(ProfileSimulationOutput.self, stage: stage,
            logicalID: "profile-simulation-result")
        let model = try #require(output.models.first { $0.instanceName.lowercased() == "d1" })
        #expect(model.modelName == "process")
        #expect(model.modelDeclarationID?.contains("occurrence:1") == true)
        #expect(model.completedPointCount == output.pointCount)
    }

    @Test func insufficientDiodeAnalysisPolicyRefusesBeforeDispatch() async throws {
        let fixture = try await diodeFixture(transient: true)
        defer { fixture.remove() }
        await #expect(throws: ProfileExecutionError.invalidRequest("diode analysis capabilities")) {
            _ = try await ProfileSPICEPreparation(projectRoot: fixture.root, workspaceSession: nil,
                preparing: SPICESimulationPreparer(), nativePreparing: SPICENativeSimulation())
                .prepare(fixture.request(settings: .init(diodeAnalysisCapabilities: DiodeAnalysisCapabilities.dc.rawValue)), stageID: "diode-owner")
        }
    }

    @Test func diodePreparationBudgetPublishesTypedRefusal() async throws {
        let fixture = try await diodeFixture()
        defer { fixture.remove() }
        let stage = try await fixture.execute(fixture.request(settings: .init(maximumDiodeRetainedBytes: 1)))
        #expect(stage.status == .blocked)
        let failure = try await fixture.decode(ProfileExecutionFailure.self, stage: stage,
            logicalID: "profile-execution-failure")
        #expect(failure.phase == .preparation)
        #expect(failure.causes.map(\.code) == ["SPICE_NATIVE_DIODE_PREPARATION_FAILED", "DIODE_PREPARATION_CAPACITY_EXCEEDED"])
        #expect(!stage.artifacts.contains { $0.logicalID == "profile-simulation-result" })
    }

    @Test func frozenDiodeEnvironmentMismatchRemainsTyped() async throws {
        let fixture = try await diodeFixture()
        defer { fixture.remove() }
        let settings = ProfileSPICESettings(ambientTemperatureOverrideCelsius: 35)
        let resources = try settings.resources()
        let prepared = try await ProfileSPICEPreparation(projectRoot: fixture.root, workspaceSession: nil,
            preparing: SPICESimulationPreparer(), nativePreparing: SPICENativeSimulation())
            .prepare(fixture.request(settings: settings), stageID: "diode-owner")
        defer { prepared.resources.close() }
        do {
            let refused = try NativeCircuitPreparer().prepare(ir: prepared.record.input.circuit,
                registry: .standard(), operatingConditions: .init(temperatureKelvin: 300.15),
                limits: prepared.record.limits, numericalLimits: prepared.record.input.configuration.numericalLimits,
                resources: resources)
            _ = consume refused
            Issue.record("Native preparation accepted a different frozen evaluation environment.")
        } catch {
            let causes = ProfileExecutionFailureClassifier().causes(error)
            #expect(causes.map(\.code) == ["SPICE_NATIVE_EVALUATION_ENVIRONMENT_FAILED", "SPICE_EVALUATION_ENVIRONMENT_MISMATCH"])
            #expect(causes.last?.context["expectedAmbientKelvinBits"] == String(308.15.bitPattern))
            #expect(causes.last?.context["actualAmbientKelvinBits"] == String(300.15.bitPattern))
        }
    }

    @Test func typedDiodeCauseChainsRetainParameterRoleAndTemperature() {
        let classifier = ProfileExecutionFailureClassifier()
        let chain = classifier.causes(SPICENativePreparationError.diodePreparation(
            .schema(.temperature(.model(.nominalTemperature), .absoluteZeroOrBelow))))
        #expect(chain.map(\.code) == ["SPICE_NATIVE_DIODE_PREPARATION_FAILED", "DIODE_PREPARATION_SCHEMA_FAILED",
            "DIODE_SCHEMA_TEMPERATURE_FAILED", "SPICE_TEMPERATURE_ABSOLUTE_ZERO_OR_BELOW"])
        #expect(chain[2].context == ["role": "model", "parameter": "11"])
        #expect(classifier.causes(DiodeSchemaFailure.unsupportedParameter(name: "tt", role: .instance)).first?.context
            == ["parameter": "tt", "role": "instance"])
    }

    @Test(arguments: ["op", "dc", "ac", "tran", "noise", "tf", "sens", "pz", "four", "mc"])
    func ordinaryEngineRetainsAllAnalysisSurfacesWithTypedDiode(_ label: String) async throws {
        let directives: [String: String] = [
            "op": ".op", "dc": ".dc V1 0 .2 .1", "ac": ".ac lin 2 1k 2k",
            "tran": ".tran 10n 2u", "noise": ".noise V(out) V1 lin 2 1k 2k",
            "tf": ".tf V(out) V1", "sens": ".sens V(out)",
            "pz": ".pz in 0 out 0 vol pz", "four": ".tran 10n 2u\n.four 1meg V(out)",
            "mc": ".mc 2 dc V1 0 .2 .1 seed=7"
        ]
        let source = """
        ordinary typed diode analysis
        .model process D is=1e-14 n=1 cjo=1p
        V1 in 0 sin(.1 .01 1meg) ac 1
        R1 in out 1k
        D1 out 0 process
        \(try #require(directives[label]))
        .end
        """
        let fixture = try await ProfileFixture.make(deck: source)
        defer { fixture.remove() }
        let outcome = try await CoreSpiceSimulationEngine().execute(.init(netlistSource: source,
            fileName: "circuit.sp", inputs: [fixture.circuit.binding.reference]))
        #expect(outcome.analysisLabel == label)
        #expect(outcome.waveformCSV.split(separator: "\n").count >= 2)
        if label == "pz" {
            #expect(outcome.measurements.contains { $0.name == "dc-gain" && $0.value.isFinite && $0.unit.isEmpty })
            #expect(outcome.measurements.allSatisfy { $0.value.isFinite })
        }
    }

    @Test(arguments: ["pol", "zer", "pz"])
    func poleZeroMetricsHonorRootSelectionAndDifferentialOutput(_ selection: String) async throws {
        let source = """
        differential typed pole zero
        V1 in ref 1
        VREF ref 0 .1
        R1 in out 1k
        C1 out ref 1n
        .pz in ref out ref vol \(selection)
        .end
        """
        let fixture = try await ProfileFixture.make(deck: source)
        defer { fixture.remove() }
        let outcome = try await CoreSpiceSimulationEngine().execute(.init(netlistSource: source,
            fileName: "circuit.sp", inputs: [fixture.circuit.binding.reference]))
        #expect(outcome.analysisLabel == "pz")
        #expect(outcome.measurements.allSatisfy { $0.value.isFinite })
        #expect(outcome.measurements.contains { $0.name == "dc-gain" && abs($0.value - 1) < 1e-9 })
        if selection == "zer" {
            #expect(!outcome.measurements.contains { $0.name.hasPrefix("pole:") })
        } else {
            let pole = try #require(outcome.measurements.first { $0.name == "pole:0:real" })
            #expect(abs(pole.value + 1e6) < 1 && pole.unit == "rad/s")
        }
        if selection == "pol" { #expect(!outcome.measurements.contains { $0.name.hasPrefix("zero:") }) }
    }

    @Test func ordinaryPolicyRetainsCallerValuesAndCancellationToken() async throws {
        let policy = CoreSpiceSimulationPolicy(diodeInputProfile: "genericDiodeV1",
            maximumDiodeRetainedBytes: 8192, maximumDiodeTemporaryBytes: 4096,
            maximumDiodeWorkUnits: 12345, diodeAnalysisCapabilities: 1,
            defaultTemperatureCelsius: 30, defaultNominalTemperatureCelsius: 25,
            ambientTemperatureOverrideCelsius: 35, nominalTemperatureOverrideCelsius: 20)
        #expect(try JSONDecoder().decode(CoreSpiceSimulationPolicy.self,
            from: JSONEncoder().encode(policy)) == policy)
        #expect(try policy.diodeProfile() == .genericDiodeV1)
        #expect(throws: CoreSpiceSimulationPolicy.PolicyError.missingDiodeAnalysisCapabilities(required: 5, permitted: 1)) {
            try policy.diodeAnalyses(required: [.dc, .transient])
        }
        let token = CancellationToken()
        token.cancel()
        do {
            _ = try await CoreSpiceSimulationEngine(policy: policy).execute(.init(
                netlistSource: "cancelled before parsing", fileName: nil, inputs: [], cancellation: token))
            Issue.record("The ordinary engine accepted a cancelled native token.")
        } catch AnalysisError.cancelled {
            #expect(token.isCancelled)
        } catch {
            Issue.record("The ordinary engine returned a different cancellation cause: \(error)")
        }
    }

    private func diodeFixture(transient: Bool = false) async throws -> ProfileFixture {
        try await ProfileFixture.make(deck: """
        typed diode host execution
        .include "model.sp"
        V1 in 0 \(transient ? "PWL(0 0 1u .2)" : "0")
        R1 in out 1k
        D1 out 0 process
        \(transient ? ".tran .1u 1u" : ".dc V1 0 .2 .1")
        .end
        """, library: ".model process D is=1e-14 n=1 cjo=1p\n", logicalNames: ["process"])
    }
}
