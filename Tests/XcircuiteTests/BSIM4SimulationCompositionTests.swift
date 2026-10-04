import CoreSpice
import Foundation
import Testing
@testable import Xcircuite

@Suite("Host BSIM4 simulation composition", .timeLimit(.minutes(1)))
struct BSIM4SimulationCompositionTests {
    private func source(analysis: String = ".op", policy: String = ".options bsim4stressiterations=8",
                        temperature: Double = 27) -> String {
        """
        Explicit host BSIM4 composition
        \(policy)
        .temp \(temperature)
        .model process nmos level=54 version=4.8.3 vth0=0.7 u0=0.05 toxe=10n
        VD d 0 1
        VG g 0 1.2 ac 1
        VS s 0 0
        VB b 0 -0.1
        M1 d g s b process w=10u l=1u
        \(analysis)
        .end
        """
    }

    private func run(_ source: String) async throws -> SimulationStageOutcome {
        try await CoreSpiceSimulationEngine().execute(SimulationExecutionRequest(
            netlistSource: source, fileName: "explicit-bsim4.cir", inputs: []))
    }

    private func drainCurrent(_ outcome: SimulationStageOutcome) throws -> [Double] {
        let waveform = try WaveformCSV.parse(outcome.waveformCSV, label: outcome.analysisLabel)
        let name = try #require(waveform.variableNames.first { $0.lowercased() == "i(vd)" })
        return try #require(waveform.series(named: name))
    }

    @Test(arguments: [".op", ".dc VG 1.0 1.2 0.1"])
    func preparationPolicySurvivesInitialAndSweepBinding(_ analysis: String) async throws {
        let outcome = try await run(source(analysis: analysis))
        let current = try drainCurrent(outcome)
        #expect(current.count == (analysis == ".op" ? 1 : 3))
        #expect(current.allSatisfy { $0.isFinite && $0 < -1e-10 })
        if current.count > 1 { #expect(current.first != current.last) }
    }

    @Test func preparationPolicySurvivesSeededMonteCarloRebinding() async throws {
        let outcome = try await run(source(analysis: ".mc 2 dc VG 1.0 1.2 0.1 seed=7"))
        #expect(outcome.analysisLabel == "mc")
        #expect(outcome.waveformCSV.hasPrefix("variable,point,mean,stdev,min,max,p5,p95\n"))
        let rows = outcome.waveformCSV.split(separator: "\n").dropFirst().filter {
            $0.split(separator: ",").first?.lowercased() == "i(vd)"
        }
        #expect(rows.count == 3)
        for row in rows {
            let fields = row.split(separator: ",")
            let mean = try #require(Double(fields[2]))
            let deviation = try #require(Double(fields[3]))
            #expect(mean.isFinite && mean < -1e-10)
            #expect(deviation == 0)
        }
    }

    @Test func missingPreparationPolicyRemainsTyped() async throws {
        await #expect(throws: BSIM4DeviceError.missingPreparationPolicy("process")) {
            _ = try await run(source(policy: ""))
        }
    }

    @Test func deckTemperatureReachesDevicePreparation() async throws {
        let nominal = try drainCurrent(try await run(source(temperature: 27)))[0]
        let hot = try drainCurrent(try await run(source(temperature: 125)))[0]
        #expect(nominal.isFinite && hot.isFinite)
        #expect(abs(nominal - hot) > 1e-8)
    }

    @Test func parsedNoiseIntentPreparesActualOutputNoise() async throws {
        let text = source(analysis: ".noise V(d) VG lin 1 1k 1k")
            .replacingOccurrences(of: "VD d 0 1", with: "VD supply 0 2\nRL supply d 1k")
            .replacingOccurrences(of: "toxe=10n", with: "toxe=10n tnoimod=2 fnoimod=0 kf=1e-25")
        let outcome = try await run(text)
        #expect(outcome.analysisLabel == "noise")
        let waveform = try WaveformCSV.parse(outcome.waveformCSV, label: "noise")
        let noise = try #require(waveform.series(named: "output_noise_density")?.first)
        #expect(noise.isFinite && noise > 0)
    }
}
