import CoreSpice
import CoreSpiceIO
import DesignFlowKernel
import Foundation
import Testing
@testable import Xcircuite

@Suite(.timeLimit(.minutes(1)))
struct ProfileOrdinaryPolicyCompatibilityTests {
    @Test(arguments: [false, true])
    func schema8AbsentPolicyExecutesThenReencodesExplicitPolicy(_ diode: Bool) async throws {
        let source = diode ? """
        retained legacy diode charge source
        .model process D is=1e-14 n=1 cjo=1p
        V1 in 0 .1
        R1 in out 1k
        D1 out 0 process
        .tran .1u 1u
        .measure tran vfinal FIND V(out) AT=1u
        .end
        """ : """
        retained legacy RC source
        V1 in 0 1
        R1 in out 1k
        C1 out 0 1n
        .tran .1u 5u
        .measure tran vfinal FIND V(out) AT=5u
        .end
        """
        let fixture = try await ProfileFixture.make(deck: source)
        defer { fixture.remove() }
        let legacy = ordinaryJSON(target: diode ? 0.1 : 1)
        let specification = try JSONDecoder().decode(XcircuiteFlowRuntimeSpec.self, from: legacy)
        let entry = try ordinaryEntry(specification)
        #expect(entry.simulationPolicy == .legacyStandard)
        #expect(entry.simulationPolicy.diodeInputProfile == "genericDiodeV1")
        let executor = try #require(specification.executors.first).makeExecutor(projectRoot: fixture.root,
            workspaceStore: fixture.store)
        let stage = try await executor.execute(stage: .init(stageID: "simulation.profile", displayName: "Legacy simulation"),
            context: fixture.context)
        #expect(stage.status == .succeeded, "\(stage.diagnostics)")
        let summary = try await fixture.decode(SimulationRunSummaryReport.self, stage: stage,
            logicalID: "simulation-summary")
        #expect(summary.summary.analysis == "tran")
        #expect(summary.expectations.first?.status == "passed")
        let encoded = try JSONEncoder().encode(specification)
        let object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let executors = try #require(object["executors"] as? [[String: Any]])
        let value = try #require(executors.first?["value"] as? [String: Any])
        let retainedPolicy = try #require(value["simulationPolicy"] as? [String: Any])
        #expect(retainedPolicy["diodeInputProfile"] as? String == "genericDiodeV1")
        #expect(retainedPolicy["defaultTemperatureCelsius"] as? Double == 27)
        #expect(retainedPolicy["defaultNominalTemperatureCelsius"] as? Double == 27)
        let reloaded = try JSONDecoder().decode(XcircuiteFlowRuntimeSpec.self, from: encoded)
        #expect(try ordinaryEntry(reloaded).simulationPolicy == entry.simulationPolicy)
    }

    @Test(arguments: ["null", "{}", "\"invalid\"", "{\"diodeInputProfile\":null}"])
    func schema8PresentInvalidPolicyRefuses(_ value: String) throws {
        let malformed = ordinaryJSON(target: 1, policy: value)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(XcircuiteFlowRuntimeSpec.self, from: malformed)
        }
    }

    @Test(arguments: [".op", ".dc V1 0 2 1", ".tran 1u 10u"])
    func schema1AbsentWholePolicyGroupPreservesValidNumericalRequest(_ command: String) async throws {
        let fixture = try await ProfileFixture.make(deck: """
        retained legacy profile source
        .include "model.sp"
        V1 out 0 1
        R1 out 0 metal
        \(command)
        .end
        """)
        defer { fixture.remove() }
        let original = ProfileSPICESettings(maximumDiodeRetainedBytes: 8192,
            randomSeed: 17, defaultTemperatureCelsius: 35)
        let legacyBytes = try legacySettingsJSON(original)
        let settings = try JSONDecoder().decode(ProfileSPICESettings.self, from: legacyBytes)
        #expect(settings.diodeInputProfile == "genericDiodeV1")
        #expect(settings.defaultNominalTemperatureCelsius == 27)
        #expect(settings.defaultTemperatureCelsius == 35 && settings.randomSeed == 17)
        #expect(settings.maximumSavedScalars == original.maximumSavedScalars)
        #expect(settings.maximumLiveBytes == original.maximumLiveBytes)
        #expect(try legacySettingsJSON(settings) == legacyBytes)
        let prepared = try await ProfileSPICEPreparation(projectRoot: fixture.root, workspaceSession: nil,
            preparing: SPICESimulationPreparer(), nativePreparing: SPICENativeSimulation())
            .prepare(fixture.request(settings: settings), stageID: "legacy-profile")
        defer { prepared.resources.close() }
        #expect(prepared.record.input.configuration.temperatureCelsius == 35)
        let output = try await SPICENativeSimulation().execute(try prepared.domain.take(), cancellation: .init())
        #expect(output.waveform.pointCount > 0 && output.statistics.newtonIterations > 0)
        #expect(output.sourceInputIdentity == prepared.record.input.sourceInputIdentity)
        #expect(output.configurationIdentity == prepared.record.configurationIdentity)
        #expect(output.executedModels.count == prepared.record.input.circuit.instances.count)
        #expect(output.executedModels.allSatisfy { $0.completedPointCount == output.waveform.pointCount })
        switch prepared.record.input.configuration.analysis {
        case .op: #expect(output.waveform.pointCount == 1)
        case .dc(_, let values, _): #expect(output.waveform.sweepValues == values)
        case .transient(let configuration): #expect(output.waveform.sweepValues.last == configuration.stopTime)
        case .network, .transferFunction, .sensitivity, .poleZero, .fourier, .ac, .noise:
            Issue.record("Unexpected analysis in schema-1 profile")

        }
        let voltage = try #require(output.waveform.variables.first { $0.name.lowercased() == "v(out)" })
        for point in 0..<output.waveform.pointCount {
            let actual = try #require(output.waveform.realValue(variable: voltage.index, point: point))
            let expected = command.hasPrefix(".dc") ? output.waveform.sweepValues[point] : 1
            #expect(abs(actual - expected) < 1e-9)
        }
        let retained = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(ProfileSPICESettings.self, from: retained) == settings)
        let explicit = try #require(JSONSerialization.jsonObject(with: retained) as? [String: Any])
        #expect(explicit["diodeInputProfile"] as? String == "genericDiodeV1")
        #expect(explicit["defaultTemperatureCelsius"] as? Double == 35)
    }

    @Test(arguments: ["diodeInputProfile", "maximumDiodeRetainedBytes", "maximumDiodeTemporaryBytes",
        "maximumDiodeWorkUnits", "diodeAnalysisCapabilities", "defaultNominalTemperatureCelsius",
        "ambientTemperatureOverrideCelsius", "nominalTemperatureOverrideCelsius"])
    func schema1PartialOrNullPolicyGroupRefuses(_ key: String) throws {
        var legacy = try #require(JSONSerialization.jsonObject(with: legacySettingsJSON(.init())) as? [String: Any])
        legacy[key] = NSNull()
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(ProfileSPICESettings.self, from: JSONSerialization.data(withJSONObject: legacy))
        }
        var current = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(ProfileSPICESettings())) as? [String: Any])
        legacy[key] = current[key] ?? 35
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(ProfileSPICESettings.self, from: JSONSerialization.data(withJSONObject: legacy))
        }
        current[key] = NSNull()
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(ProfileSPICESettings.self, from: JSONSerialization.data(withJSONObject: current))
        }
        current[key] = ["malformed": true]
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(ProfileSPICESettings.self, from: JSONSerialization.data(withJSONObject: current))
        }
    }

    private func ordinaryEntry(_ specification: XcircuiteFlowRuntimeSpec) throws -> XcircuiteFlowStageExecutorSpec.CoreSpiceSimulation {
        guard case .coreSpiceSimulation(let value) = try #require(specification.executors.first) else {
            throw ProfileExecutionError.invalidRequest("ordinary simulation fixture")
        }
        return value
    }

    private func ordinaryJSON(target: Double, policy: String? = nil) -> Data {
        let field = policy.map { ",\"simulationPolicy\":\($0)" } ?? ""
        return Data("""
        {"schemaVersion":8,"executors":[{"kind":"coreSpiceSimulation","value":{
        "stageID":"simulation.profile","netlistInput":{"kind":"path","value":"circuit.sp"},
        "expectations":[{"name":"vfinal","target":\(target),"tolerance":0.000001}],"tool":{}\(field)}}]}
        """.utf8)
    }

    private func legacySettingsJSON(_ settings: ProfileSPICESettings) throws -> Data {
        var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? [String: Any])
        for key in ["diodeInputProfile", "maximumDiodeRetainedBytes", "maximumDiodeTemporaryBytes",
            "maximumDiodeWorkUnits", "diodeAnalysisCapabilities", "defaultNominalTemperatureCelsius",
            "ambientTemperatureOverrideCelsius", "nominalTemperatureOverrideCelsius"] {
            fields.removeValue(forKey: key)
        }
        return try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
    }
}
