import CoreSpice
import CoreSpiceIO
import Foundation
import Testing
@testable import Xcircuite

@Suite("Host BSIM4 simulation composition", .timeLimit(.minutes(1)))
struct BSIM4SimulationCompositionTests {
    @Test(arguments: ["dc", "ac", "tran", "noise"])
    func exactBSIM45RunsThroughThePublicNativeEngine(_ analysis: String) async throws {
        let directive: String
        switch analysis {
        case "dc": directive = ".dc VG 1 1.5 .25"
        case "ac": directive = ".ac lin 3 1k 10k"
        case "tran": directive = ".tran 10p 100p"
        default: directive = ".noise V(d) VG lin 3 1k 10k"
        }
        let outcome = try await run("""
        exact BSIM45 host execution
        .options bsim4stressiterations=8
        .model process nmos level=54 version=4.5 toxe=10n vth0=.7 u0=.05 tnoimod=1 fnoimod=0 kf=1e-25
        VD supply 0 2
        RL supply d 1k
        VG g 0 \(analysis == "tran" ? "sin(1.2 .01 10Meg)" : "1.2") ac 1
        M1 d g 0 0 process l=1u w=10u nf=2 m=3 trnqsmod=1
        \(directive)
        .end
        """)
        #expect(outcome.analysisLabel == analysis)
        let waveform = try WaveformCSV.parse(outcome.waveformCSV, label: analysis)
        #expect(waveform.pointCount >= 3)
        if analysis == "noise" {
            let values = try #require(waveform.series(named: "output_noise_density"))
            #expect(values.allSatisfy { $0 > 0 })
        } else if analysis == "ac" {
            let values = try #require(waveform.series(named: "V(d)_real"))
            #expect(values.allSatisfy { $0 < 0 })
        } else {
            let values = try #require(waveform.series(named: "V(d)"))
            #expect(values.allSatisfy { $0 > 0 && $0 < 2 })
            #expect(values.first != values.last)
        }
    }

    @Test func unknownBSIMReleaseDoesNotSubstitute45Or483() async throws {
        await #expect(throws: MOSResolutionFailure.schema(.unsupportedRelease(level: 54, version: "4.62"))) {
            _ = try await run(source().replacingOccurrences(of: "version=4.8.3", with: "version=4.62"))
        }
    }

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

    @Test(arguments: ["4.5", "4.8.3"])
    func missingPreparationPolicyRemainsTyped(_ version: String) async throws {
        await #expect(throws: BSIM4DeviceError.missingPreparationPolicy("process")) {
            _ = try await run(source(policy: "").replacingOccurrences(of: "version=4.8.3", with: "version=\(version)"))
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
    @Test func selectedFamilyMatchesExactModelAndUnusedAnalysisDoesNotEvaluate() async throws {
        let base = source(analysis: ".dc VG 0.8 1.0 0.1\n.ac lin 1 {missing_unused} 1k", policy: "")
            .replacingOccurrences(of: ".model process nmos level=54 version=4.8.3 vth0=0.7 u0=0.05 toxe=10n",
                with: ".model process nmos level=49 version=3.3.0 vth0=0.4 u0=500 tox=10n")
        let binned = base.replacingOccurrences(of: ".model process nmos level=49 version=3.3.0 vth0=0.4 u0=500 tox=10n",
            with: ".model process.1 nmos level=49 version=3.3.0 lmin=0.1u lmax=2u wmin=1u wmax=20u vth0=0.4 u0=500 tox=10n\n.model process.2 nmos level=49 version=3.3.0 lmin=3u lmax=5u wmin=1u wmax=20u vth0=0.9 u0=500 tox=10n")
        let exact = try drainCurrent(try await run(base))
        let selected = try drainCurrent(try await run(binned))
        #expect(exact.count == 3 && selected.count == 3)
        for index in exact.indices { #expect(abs(exact[index] - selected[index]) < 1e-12) }
    }

    @Test func transientUICRetainsSourceInitialCondition() async throws {
        let outcome = try await run(initialConditionSource("2"))
        let waveform = try WaveformCSV.parse(outcome.waveformCSV, label: "tran")
        let name = try #require(waveform.variableNames.first { $0.lowercased() == "v(out)" })
        let voltage = try #require(waveform.series(named: name)?.first)
        #expect(abs(voltage - 2) < 1e-12)
    }

    @Test func monteCarloTransientResolvesSourceInitialCondition() async throws {
        do {
            _ = try await run(initialConditionSource("{missing_voltage}", analysis: ".mc 2 tran 1n 10n seed=7"))
            Issue.record("Monte Carlo ignored its source initial condition")
        } catch let failure as SPICENodeVoltageResolutionError {
            guard case .evaluation(let node, let cause) = failure,
                  let resolution = cause as? MOSResolutionFailure, case .undefinedParameter = resolution else { throw failure }
            #expect(node.lowercased() == "out")
        }
    }

    @Test(arguments: [".ic", ".nodeset"])
    func sourceNodeVoltageUndefinedParameterRemainsTyped(_ directive: String) async throws {
        let source = initialConditionSource("2").replacingOccurrences(of: ".ic V(out)=2",
            with: "\(directive) V(out)={missing_voltage}")
        do {
            _ = try await run(source)
            Issue.record("Undefined source node voltage unexpectedly executed")
        } catch let failure as SPICENodeVoltageResolutionError {
            guard case .evaluation(let node, let cause) = failure,
                  let resolution = cause as? MOSResolutionFailure, case .undefinedParameter = resolution else { throw failure }
            #expect(node.lowercased() == "out")
        }
    }

    @Test func sourceInitialConditionSharesCircuitRandomStream() async throws {
        let source = initialConditionSource("{rand()}")
            .replacingOccurrences(of: "R1 out 0 1k", with: "R1 out 0 {1000+rand()}")
        let waveform = try WaveformCSV.parse(try await run(source).waveformCSV, label: "tran")
        let name = try #require(waveform.variableNames.first { $0.lowercased() == "v(out)" })
        let voltage = try #require(waveform.series(named: name)?.first)
        #expect(abs(voltage - 0.33112028100185353) < 1e-12)
    }

    @Test(arguments: [".tran 1n 10n", ".mc 2 tran 1n 10n seed=7"])
    func sourceInitialConditionWithoutUICIsExplicitlyRefused(_ analysis: String) async throws {
        await #expect(throws: CoreSpiceSimulationEngine.EngineError.unsupportedAnalysis("IC requires transient UIC")) {
            _ = try await run(initialConditionSource("2", analysis: analysis))
        }
    }

    @Test func sourceNodesetWithUICIsExplicitlyRefused() async throws {
        let source = initialConditionSource("2").replacingOccurrences(of: ".ic V(out)=2",
            with: ".nodeset V(out)=2")
        do {
            _ = try await run(source)
            Issue.record("UIC skipped the source node set without refusing it")
        } catch let failure as SPICESimulationPreparationError {
            guard case .unsupportedCapability(let capability) = failure else { throw failure }
            #expect(capability == "Nodeset with UIC skips its DC application")
        }
    }

    private func initialConditionSource(_ value: String, analysis: String = ".tran 1n 10n uic") -> String {
        """
        Host source initial condition
        R1 out 0 1k
        C1 out 0 1n
        .ic V(out)=\(value)
        \(analysis)
        .end
        """
    }

}
