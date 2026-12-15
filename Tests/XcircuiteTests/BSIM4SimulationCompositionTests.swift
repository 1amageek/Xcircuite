import CoreSpice
import CoreSpiceIO
import Foundation
import Testing
@testable import Xcircuite

@Suite("Host BSIM4 simulation composition", .timeLimit(.minutes(1)))
struct BSIM4SimulationCompositionTests {
    @Test(arguments: ["4.5", "4.8.3", "4.62", "3.3.0"],
          [".op", ".dc VG 1 1.2 .1", ".ac lin 3 1k 10k", ".tran 10p 100p",
           ".noise V(d) VG lin 3 1k 10k", ".mc 2 dc VG 1.0 1.2 0.1 seed=7"])
    func unboundCompactModelPreservesSource(_ version: String, _ analysis: String) async throws {
        let level = version == "3.3.0" ? 49 : 54
        let deck = source(analysis: analysis).replacingOccurrences(of: "level=1 vto=0.7 kp=50u",
            with: "level=\(level) version=\(version)")
        do {
            _ = try await run(deck)
            Issue.record("Executed an unbound compact model")
        } catch let failure as MOSResolutionFailure {
            guard case .osdiBindingRequired(let requestedLevel, let requestedVersion, let location) = failure
            else { throw failure }
            #expect(requestedLevel == level && requestedVersion == version)
            #expect(location.path == "explicit-bsim4.cir" && location.line == 3)
            let causes = ProfileExecutionFailureClassifier().causes(failure)
            #expect(causes == [.init("MOS_OSDI_BINDING_REQUIRED", [
                "level": String(level), "version": version, "path": "explicit-bsim4.cir", "line": "3"
            ])])
        }
    }

    @Test func removedStressOptionIsRejectedBeforeExpressionEvaluation() async throws {
        do {
            _ = try await run("Removed policy\n.options bsim4stressiterations={missing+rand()}\nR1 d 0 1k\n.op\n.end\n")
            Issue.record("Executed the retired stress policy")
        } catch let failure as SPICEAnalysisOptionError {
            guard case .unsupportedOptionValue(let name, _, let reason) = failure else { throw failure }
            #expect(name == "bsim4stressiterations" && reason.contains("OSDI"))
        }
    }

    @Test func typedReasonsSurviveProfileClassification() {
        let classifier = ProfileExecutionFailureClassifier()
        let prepare = SPICENativePreparationError.osdi(.identityMismatch)
        #expect(classifier.causes(prepare).map(\.code) == ["SPICE_OSDI_PREPARATION_FAILED", "OSDI_IDENTITY_MISMATCH"])
        let execute = SPICENativeExecutionError.osdi(.cleanup(primary: .nonfiniteEvaluation, secondary: .busy))
        #expect(classifier.causes(execute).map(\.code) == ["SPICE_OSDI_EXECUTION_FAILED",
            "OSDI_CLEANUP_FAILED", "OSDI_NONFINITE_EVALUATION", "OSDI_BUSY"])
        let pole = AnalysisError.unsupportedPoleZeroDevice(instance: "M1", reason: "dynamic")
        #expect(classifier.causes(pole) == [.init("SPICE_UNSUPPORTED_POLE_ZERO_DEVICE",
            ["instance": "M1", "reason": "dynamic"])])
        let node = TransientExecutionError.unknownErrorControlVariable(.nodeVoltage(.init(id: 7)))
        let branch = TransientExecutionError.unknownErrorControlVariable(.branchCurrent(.init(id: 4)))
        #expect(classifier.causes(node) == [.init("SPICE_UNKNOWN_ERROR_CONTROL_VARIABLE", ["node": "7"])])
        #expect(classifier.causes(branch) == [.init("SPICE_UNKNOWN_ERROR_CONTROL_VARIABLE", ["branch": "4"])])
    }

    private func source(analysis: String = ".op", temperature: Double = 27) -> String {
        """
        Explicit classical MOS
        .temp \(temperature)
        .model process nmos level=1 vto=0.7 kp=50u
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

    @Test func deckTemperatureReachesDevicePreparation() async throws {
        for temperature in [27.0, 125.0] {
            let outcome = try await run("""
            Temperature-dependent resistor
            .temp \(temperature)
            .options tnom=27
            VD d 0 1
            R1 d 0 1k tc1=.001
            .op
            .end
            """)
            let current = try drainCurrent(outcome)
            let expected = -1 / (1000 * (1 + 0.001 * (temperature - 27)))
            #expect(current.count == 1)
            #expect(abs(try #require(current.first) - expected) < 1e-12)
        }
    }

    @Test func parsedNoiseIntentPreparesActualOutputNoise() async throws {
        let text = source(analysis: ".noise V(d) VG lin 1 1k 1k")
            .replacingOccurrences(of: "VD d 0 1", with: "VD supply 0 2\nRL supply d 1k")
        let outcome = try await run(text)
        #expect(outcome.analysisLabel == "noise")
        let waveform = try WaveformCSV.parse(outcome.waveformCSV, label: "noise")
        let noise = try #require(waveform.series(named: "output_noise_density")?.first)
        #expect(noise.isFinite && noise > 0)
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
