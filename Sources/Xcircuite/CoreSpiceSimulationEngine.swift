import CircuiteFoundation
import Foundation
import CoreSpice
import CoreSpiceDiodeContracts
import CoreSpiceIO
import CoreSpiceWaveform

/// In-process CoreSpice driver for the simulation flow stage: parse →
/// lower → compile → bind → run the netlist's own first analysis
/// directive (`.op`, `.dc`, `.ac`, `.tran`, `.noise`, `.tf`, `.sens`,
/// `.pz`, `.four`, or `.mc`; nothing defaults to `.op`)
/// → evaluate the netlist's `.measure` statements.
public struct CoreSpiceSimulationEngine: SimulationExecuting {
    private struct SourceNodeVoltages {
        let initial: [Node: Double]
        let guesses: [Node: Double]
    }
    private let transientPolicy: SimulationGoldenTransientPolicy?
    private let policy: CoreSpiceSimulationPolicy
    private let producerIdentifier: String
    private let producerVersion: String

    public enum EngineError: Error, LocalizedError, Equatable {
        case missingAnalysisDirective
        case unsupportedAnalysis(String)
        case missingDeviceDescriptor(String)

        public var errorDescription: String? {
            switch self {
            case .missingAnalysisDirective:
                return "No simulation analysis directive was found. Add an explicit .op, .dc, .ac, .tran, .noise, .tf, .sens, .pz, .four, or .mc directive."
            case .unsupportedAnalysis(let kind):
                return "The simulation stage supports .op, .dc, .ac, .tran, .noise, .tf, .sens, .pz, .four, and .mc; the netlist asks for \(kind)."
            case .missingDeviceDescriptor(let type):
                return "No device descriptor is registered for '\(type)'."
            }
        }
    }

    public init(
        policy: CoreSpiceSimulationPolicy = .init(),
        producerIdentifier: String = "corespice",
        producerVersion: String = "1.0.0"
    ) {
        self.init(policy: policy, producerIdentifier: producerIdentifier,
                  producerVersion: producerVersion, transientPolicy: nil)
    }

    init(policy: CoreSpiceSimulationPolicy = .init(), producerIdentifier: String = "corespice",
         producerVersion: String = "1.0.0", transientPolicy: SimulationGoldenTransientPolicy?) {
        self.transientPolicy = transientPolicy
        self.policy = policy
        self.producerIdentifier = producerIdentifier
        self.producerVersion = producerVersion
    }

    public func execute(_ request: SimulationExecutionRequest) async throws -> SimulationStageOutcome {
        let startedAt = Date()
        let analysis = try await runAnalysis(
            netlistSource: request.netlistSource,
            fileName: request.fileName, cancellation: request.cancellation
        )
        let completedAt = Date()
        let execution = try CoreSpiceSimulationExecution(
            artifacts: [],
            invocation: ExecutionInvocation.inProcess(
                entryPoint: "CoreSpiceSimulationEngine.execute"
            ),
            environment: ExecutionEnvironmentFingerprint(
                platform: "macOS",
                architecture: Self.architecture,
                toolchain: "Swift"
            ),
            startedAt: startedAt,
            completedAt: completedAt
        )
        let executableIdentity = try XcircuiteRuntimeProducerIdentity.current()
        let result = try CoreSpiceSimulationResult(
            request: CoreSpiceSimulationRequest(inputs: request.inputs),
            execution: execution,
            producer: ProducerIdentity(
                kind: .engine,
                identifier: producerIdentifier,
                version: producerVersion,
                build: executableIdentity.build
            )
        )
        return SimulationStageOutcome(
            analysisLabel: analysis.analysisLabel,
            measurements: analysis.measurements,
            waveformCSV: analysis.waveformCSV,
            coreSpiceResult: result
        )
    }

    private func runAnalysis(
        netlistSource: String,
        fileName: String?, cancellation: CancellationToken
    ) async throws -> SimulationAnalysisOutput {
        if cancellation.isCancelled { throw AnalysisError.cancelled }
        try Task.checkCancellation()
        let csvExporter = SimulationWaveformCSVExporter()
        let netlist = try await SPICEIO.parse(netlistSource, fileName: fileName).get()
        let resolutionLimits = try CoreSpiceExecutionPolicy.resolutionLimits()
        let compiled = try NetlistLowering.compile(netlist, limits: resolutionLimits)
        var session = try NetlistLowering.beginEvaluation(compiled, profile: CoreSpiceExecutionPolicy.profile,
            limits: resolutionLimits, seed: CoreSpiceExecutionPolicy.seed,
            temperaturePolicy: policy.temperaturePolicy())
        let options = try SPICEAnalysisOptions.resolve(from: compiled, session: &session)
        guard let analysis = try firstAnalysis(of: compiled, session: &session) else {
            throw EngineError.missingAnalysisDirective
        }
        if case .monteCarlo(let spec) = analysis {
            let parametric = try await runMonteCarlo(spec: spec, compiled: compiled, cancellation: cancellation)
            return SimulationAnalysisOutput(analysisLabel: "mc", measurements: [],
                waveformCSV: try csvExporter.csv(from: parametric))
        }
        try session.lower(geometryScale: options.geometryScale, diodeProfile: policy.diodeProfile())
        let nodeVoltages = try resolveNodeVoltages(session: &session, analysis: analysis)
        let lowered = try session.finish()
        defer { withExtendedLifetime(lowered) {} }
        let circuit = try prepareNative(lowered.circuit, options: options, analysis: analysis, nodeVoltages: nodeVoltages)
        let plan = circuit.plan
        let solver = SparseLUSolver()
        let waveform: WaveformData
        let label: String
        var poleZeroMeasurements: [SimulationMeasurementValue] = []

        switch analysis {
        case .op:
            let completedRun = try await DCAnalysis(config: options.convergence, nodeInitialGuess: nodeVoltages.guesses).run(
                circuit: consume circuit,
                solver: solver,
                observer: nil,
                cancellation: cancellation
            )
            defer { withExtendedLifetime(completedRun) {} }
            let result = completedRun.result
            waveform = WaveformData.from(
                dcResult: result,
                topology: plan.topology.circuitTopology,
                title: "Operating Point"
            )
            label = "op"
        case .transient(let spec):
            let config = try transientConfig(from: spec, options: options, nodeVoltages: nodeVoltages)
            let completedRun = try await TransientAnalysis(
                config: config,
                convergenceConfig: options.convergence
            ).run(
                circuit: consume circuit,
                solver: solver,
                observer: nil,
                cancellation: cancellation
            )
            defer { withExtendedLifetime(completedRun) {} }
            let result = completedRun.result
            waveform = try WaveformData.from(
                transientResult: result,
                topology: plan.topology.circuitTopology,
                title: "Transient"
            )
            label = "tran"
        case .dc(let spec):
            let start = try requiredNumeric(spec.startValue, label: ".dc start value")
            let stop = try requiredNumeric(spec.stopValue, label: ".dc stop value")
            let step = try requiredNumeric(spec.stepValue, label: ".dc step value")
            guard step != 0, step.isFinite else {
                throw EngineError.unsupportedAnalysis(".dc without a finite non-zero step value")
            }
            let values = strideInclusive(from: start, through: stop, by: step)
            guard !values.isEmpty else {
                throw EngineError.unsupportedAnalysis(".dc sweep produced no points")
            }
            let sourceName = try validatedSweepSource(spec.source, in: plan, label: ".dc")
            let completedSweep = try await DCAnalysis(config: options.convergence, nodeInitialGuess: nodeVoltages.guesses).runSweep(
                circuit: consume circuit, source: sourceName, values: values,
                solver: solver, observer: nil, cancellation: cancellation)
            defer { withExtendedLifetime(completedSweep) {} }
            let sweepResult = completedSweep.result
            waveform = WaveformData.from(
                sweepResult: sweepResult,
                topology: plan.topology.circuitTopology,
                title: "DC Sweep"
            )
            label = "dc"
        case .ac(let spec):
            let sweep = try frequencySweep(from: spec)
            let completedRun = try await ACAnalysis(sweep: sweep, dcConfig: options.convergence).run(
                circuit: consume circuit,
                solver: solver,
                observer: nil,
                cancellation: cancellation
            )
            defer { withExtendedLifetime(completedRun) {} }
            let result = completedRun.result
            waveform = WaveformData.from(
                acResult: result,
                topology: plan.topology.circuitTopology,
                title: "AC"
            )
            label = "ac"
        case .noise(let spec):
            try requireGroundReference(spec.referenceNode, label: ".noise reference node")
            let outputNode = try node(named: spec.outputNode, in: plan)
            let sweep = try frequencySweep(from: spec)
            let completedRun = try await NoiseAnalysis(
                outputNode: outputNode,
                inputSourceName: spec.inputSource,
                sweep: sweep,
                dcConfig: options.convergence
            ).run(
                circuit: consume circuit,
                solver: solver,
                observer: nil,
                cancellation: cancellation
            )
            defer { withExtendedLifetime(completedRun) {} }
            let result = completedRun.result
            waveform = WaveformData.from(noiseResult: result, title: "Noise")
            label = "noise"
        case .transferFunction(let spec):
            let outputNode = try outputNode(from: spec.output, in: plan, label: ".tf output")
            let completedRun = try await TransferFunctionAnalysis(
                outputNode: outputNode,
                inputSourceName: spec.input,
                dcConfig: options.convergence
            ).run(
                circuit: consume circuit,
                solver: solver,
                observer: nil,
                cancellation: cancellation
            )
            defer { withExtendedLifetime(completedRun) {} }
            let result = completedRun.result
            waveform = WaveformData.from(transferFunctionResult: result, title: "Transfer Function")
            label = "tf"
        case .sensitivity(let spec):
            guard spec.acSpec == nil else {
                throw EngineError.unsupportedAnalysis(".sens ac")
            }
            let outputNode = try outputNode(from: spec.output, in: plan, label: ".sens output")
            let completedRun = try await SensitivityAnalysis(
                outputNode: outputNode,
                dcConfig: options.convergence,
                deviceBinding: StandardCircuitDeviceBinding(registry: options.deviceRegistry(),
                    operatingConditions: options.operatingConditions())
            ).run(
                circuit: consume circuit,
                solver: solver,
                observer: nil,
                cancellation: cancellation
            )
            defer { withExtendedLifetime(completedRun) {} }
            let result = completedRun.result
            waveform = WaveformData.from(sensitivityResult: result, title: "Sensitivity")
            label = "sens"
        case .poleZero(let spec):
            let positive = try node(named: spec.inputNode, in: plan)
            let reference = try node(named: spec.inputReference, in: plan)
            let input: PoleZeroInput = spec.transferType == .voltage
                ? .voltage(positive: positive, reference: reference)
                : .current(positive: positive, reference: reference)
            let completedRun = try await PoleZeroAnalysis(
                input: input, outputPositiveNode: node(named: spec.outputNode, in: plan),
                outputReferenceNode: node(named: spec.outputReference, in: plan),
                dcConfig: options.convergence
            ).run(circuit: consume circuit, solver: solver, observer: nil, cancellation: cancellation)
            defer { withExtendedLifetime(completedRun) {} }
            let result = try PoleZeroResult(
                poles: spec.analysisType == .zeros ? [] : completedRun.result.poles,
                zeros: spec.analysisType == .poles ? [] : completedRun.result.zeros,
                dcGain: completedRun.result.dcGain, variableMap: completedRun.result.variableMap)
            poleZeroMeasurements = [.init(name: "dc-gain", value: result.dcGain, unit: "")]
            for (index, pole) in result.poles.enumerated() {
                poleZeroMeasurements.append(.init(name: "pole:\(index):real", value: pole.real, unit: "rad/s"))
                poleZeroMeasurements.append(.init(name: "pole:\(index):imag", value: pole.imag, unit: "rad/s"))
            }
            for (index, zero) in result.zeros.enumerated() {
                poleZeroMeasurements.append(.init(name: "zero:\(index):real", value: zero.real, unit: "rad/s"))
                poleZeroMeasurements.append(.init(name: "zero:\(index):imag", value: zero.imag, unit: "rad/s"))
            }
            waveform = WaveformData.from(poleZeroResult: result, title: "Pole-Zero")
            label = "pz"
        case .fourier(let spec, let transientSpec):
            let fundamentalFrequency = try requiredNumeric(spec.frequency, label: ".four frequency")
            guard fundamentalFrequency > 0 else {
                throw EngineError.unsupportedAnalysis(".four requires a positive fundamental frequency")
            }
            let outputNodes = try spec.outputs.map {
                try outputNode(from: $0, in: plan, label: ".four output")
            }
            guard !outputNodes.isEmpty else {
                throw EngineError.unsupportedAnalysis(".four requires at least one voltage output")
            }
            let completedRun = try await FourierAnalysis(
                fundamentalFrequency: fundamentalFrequency,
                outputNodes: outputNodes,
                transientConfig: try transientConfig(from: transientSpec, options: options, nodeVoltages: nodeVoltages),
                convergenceConfig: options.convergence
            ).run(
                circuit: consume circuit,
                solver: solver,
                observer: nil,
                cancellation: cancellation
            )
            defer { withExtendedLifetime(completedRun) {} }
            let result = completedRun.result
            waveform = WaveformData.from(fourierResult: result, title: "Fourier")
            label = "four"
        case .monteCarlo:
            throw EngineError.unsupportedAnalysis("Monte Carlo dispatch after native preparation")
        }

        let measures = netlist.controls.compactMap { control -> MeasureSpec? in
            if case .measure(let measure) = control { return measure }
            return nil
        }
        let measurements = poleZeroMeasurements + (try SPICEMeasureEvaluator()
            .evaluate(measures: measures, waveform: waveform)
            .map { SimulationMeasurementValue(name: $0.name, value: $0.value, unit: $0.unit) })

        return SimulationAnalysisOutput(
            analysisLabel: label,
            measurements: measurements,
            waveformCSV: try csvExporter.csv(from: waveform)
        )
    }

    // MARK: - Internals

    private enum StageAnalysis {
        case op
        case dc(DCAnalysisSpec)
        case ac(ACAnalysisSpec)
        case transient(TransientAnalysisSpec)
        case noise(NoiseAnalysisSpec)
        case transferFunction(TransferFunctionSpec)
        case sensitivity(SensitivitySpec)
        case poleZero(PoleZeroSpec)
        case fourier(FourierSpec, TransientAnalysisSpec)
        case monteCarlo(MonteCarloSpec)
    }

    private struct SimulationAnalysisOutput: Sendable {
        let analysisLabel: String
        let measurements: [SimulationMeasurementValue]
        let waveformCSV: String
    }

    private static var architecture: String {
#if arch(arm64)
        "arm64"
#elseif arch(x86_64)
        "x86_64"
#else
        "unknown"
#endif
    }

    private func numeric(_ value: ParsedParameterValue?) -> Double? {
        switch value {
        case .numeric(let n):
            return n
        case .expression(let expression):
            if case .literal(let n) = expression { return n }
            return nil
        default:
            return nil
        }
    }

    private func requiredNumeric(_ value: ParsedParameterValue, label: String) throws -> Double {
        guard let numericValue = numeric(value), numericValue.isFinite else {
            throw EngineError.unsupportedAnalysis("\(label) must be a finite numeric value")
        }
        return numericValue
    }

    private func firstAnalysis(of compiled: CompiledNetlist,
                               session: inout NetlistLoweringSession) throws -> StageAnalysis? {
        let netlist = compiled.source
        func selected(_ index: Int, session: inout NetlistLoweringSession) throws -> ParsedAnalysisCommand {
            try SPICEAnalysisCommands.resolve(netlist.analyses[index], at: index, from: compiled, session: &session)
        }
        if let index = netlist.analyses.firstIndex(where: { if case .monteCarlo = $0 { return true }; return false }),
           case .monteCarlo(let spec) = try selected(index, session: &session) { return .monteCarlo(spec) }
        if let index = netlist.analyses.firstIndex(where: { if case .fourier = $0 { return true }; return false }) {
            guard let transient = netlist.analyses.firstIndex(where: { if case .transient = $0 { return true }; return false }),
                  case .fourier(let spec) = try selected(index, session: &session),
                  case .transient(let transientSpec) = try selected(transient, session: &session) else {
                throw EngineError.unsupportedAnalysis(".four without .tran")
            }
            return .fourier(spec, transientSpec)
        }
        for index in netlist.analyses.indices {
            switch try selected(index, session: &session) {
            case .op: return .op
            case .dc(let spec):
                guard spec.source2 == nil else { throw EngineError.unsupportedAnalysis(".dc nested sweeps") }
                return .dc(spec)
            case .ac(let spec): return .ac(spec)
            case .transient(let spec): return .transient(spec)
            case .noise(let spec): return .noise(spec)
            case .transferFunction(let spec): return .transferFunction(spec)
            case .sensitivity(let spec): return .sensitivity(spec)
            case .poleZero(let spec): return .poleZero(spec)
            default: continue
            }
        }
        return nil
    }

    private func resolveNodeVoltages(session: inout NetlistLoweringSession,
                                     analysis: StageAnalysis) throws -> SourceNodeVoltages {
        guard let ir = session.circuit else { throw EngineError.unsupportedAnalysis("Missing lowered circuit") }
        let compiled = session.compiled
        let resolver = SPICENodeVoltageResolver()
        let initial = try resolver.resolve(.initialConditions, compiled: compiled, session: &session, circuit: ir)
        let guesses = try resolver.resolve(.nodeSets, compiled: compiled, session: &session, circuit: ir)
        switch analysis {
        case .transient(let spec), .fourier(_, let spec):
            guard initial.isEmpty || spec.useInitialConditions else {
                throw EngineError.unsupportedAnalysis("IC requires transient UIC")
            }
            guard !spec.useInitialConditions || guesses.isEmpty else {
                throw SPICESimulationPreparationError.unsupportedCapability("Nodeset with UIC skips its DC application")
            }
        case .op, .dc:
            guard initial.isEmpty else { throw EngineError.unsupportedAnalysis("IC requires transient UIC") }
        default:
            guard initial.isEmpty, guesses.isEmpty else {
                throw EngineError.unsupportedAnalysis("Source node voltages are unsupported for this analysis")
            }
        }
        return SourceNodeVoltages(initial: initial, guesses: guesses)
    }

    private func prepareNative(_ ir: CircuitIR, options: SPICEAnalysisOptions,
                               analysis: StageAnalysis, nodeVoltages: SourceNodeVoltages) throws -> PreparedNativeCircuit {
        var capabilities: MOSAnalysisCapabilities = [.dc]
        var diodeAnalyses: DiodeAnalysisCapabilities = [.dc]
        var numerical = options.executionLimits ?? CoreSpiceExecutionPolicy.numericalLimits
        switch analysis {
        case .ac, .poleZero: capabilities.insert(.ac); diodeAnalyses.insert(.ac)
        case .noise: capabilities.formUnion([.ac, .noise]); diodeAnalyses.formUnion([.ac, .noise])
        case .transient(let spec):
            capabilities.insert(.transient); diodeAnalyses.insert(.transient); numerical = try transientConfig(from: spec, options: options, nodeVoltages: nodeVoltages).requiredExecutionLimits()
        case .fourier(_, let spec):
            capabilities.insert(.transient); diodeAnalyses.insert(.transient); numerical = try transientConfig(from: spec, options: options, nodeVoltages: nodeVoltages).requiredExecutionLimits()
        default: break
        }
        return try NativeCircuitPreparer().prepare(ir: ir, registry: options.deviceRegistry(),
            operatingConditions: options.operatingConditions(),
            limits: CoreSpiceExecutionPolicy.nativeLimits(options: options, capabilities: capabilities,
                diodeLimits: policy.diodeLimits(),
                diodeAnalyses: policy.diodeAnalyses(required: diodeAnalyses)),
            numericalLimits: numerical, resources: CoreSpiceExecutionPolicy.resources())
    }

    private func transientConfig(
        from spec: TransientAnalysisSpec,
        options: SPICEAnalysisOptions,
        nodeVoltages: SourceNodeVoltages
    ) throws -> TransientConfig {
        guard let stop = numeric(spec.stopTime), stop > 0, stop.isFinite else {
            throw EngineError.unsupportedAnalysis(".tran without a positive stop time")
        }
        let step = numeric(spec.stepTime) ?? (stop / 50.0)
        guard step > 0, step.isFinite else {
            throw EngineError.unsupportedAnalysis(".tran without a positive time step")
        }
        var selected = options
        if let transientPolicy {
            guard options.transient.gradedGridResolution == nil,
                  !options.executionLimitOptionsPresent, options.executionLimits == nil else {
                throw SimulationGoldenTransientPolicy.PolicyError.conflictingSourceOptions
            }
            selected.transient.gradedGridResolution = transientPolicy.gradedGridResolution
        }
        return try selected.transientConfig(
            executionLimits: transientPolicy?.limits ?? CoreSpiceExecutionPolicy.numericalLimits,
            stopTime: stop,
            stepTime: step,
            startTime: numeric(spec.startTime),
            maxStep: numeric(spec.maxStep),
            useInitialConditions: spec.useInitialConditions,
            initialNodeVoltages: nodeVoltages.initial, nodeVoltageGuesses: nodeVoltages.guesses
        )
    }

    private func runMonteCarlo(spec: MonteCarloSpec, compiled: CompiledNetlist,
        cancellation: CancellationToken) async throws -> ParametricWaveformData {
        guard spec.iterations > 0,
              let commandIndex = compiled.source.analyses.firstIndex(where: { if case .monteCarlo = $0 { return true }; return false }) else {
            throw EngineError.unsupportedAnalysis(".mc requires a source command and positive iteration count")
        }
        var runs: [ParametricWaveformData.Run] = []; runs.reserveCapacity(spec.iterations)
        let limits = try CoreSpiceExecutionPolicy.resolutionLimits()
        let baseSeed = UInt64(spec.seed ?? 1)
        for index in 0..<spec.iterations {
            if cancellation.isCancelled { throw AnalysisError.cancelled }
            let seed = baseSeed &+ UInt64(index)
            var session = try NetlistLowering.beginEvaluation(compiled, profile: CoreSpiceExecutionPolicy.profile,
                limits: limits, seed: seed, temperaturePolicy: policy.temperaturePolicy())
            let options = try SPICEAnalysisOptions.resolve(from: compiled, session: &session)
            guard case .monteCarlo(let sample) = try SPICEAnalysisCommands.resolve(
                compiled.source.analyses[commandIndex], at: commandIndex, from: compiled, session: &session) else {
                throw EngineError.unsupportedAnalysis("Monte Carlo command identity")
            }
            try session.lower(geometryScale: options.geometryScale, diodeProfile: policy.diodeProfile())
            let nodeVoltages = try resolveNodeVoltages(session: &session, analysis: monteCarloStage(sample.analysis))
            let lowered = try session.finish()
            let waveform = try await runMonteCarloInnerAnalysis(sample.analysis,
                lowered: lowered, options: options, nodeVoltages: nodeVoltages, cancellation: cancellation)
            runs.append(.init(index: index, parameters: ["run": Double(index)], waveform: waveform))
        }
        return ParametricWaveformData(runs: runs, analysisType: runs.first?.waveform.metadata.analysisType ?? .dc,
            title: "Monte Carlo", parameterNames: ["run"])
    }

    private func monteCarloStage(_ analysis: ParsedAnalysisCommand) throws -> StageAnalysis {
        switch analysis {
        case .op: return .op
        case .transient(let spec): return .transient(spec)
        case .ac(let spec): return .ac(spec)
        case .dc(let spec): return .dc(spec)
        default: throw EngineError.unsupportedAnalysis(".mc inner \(analysis)")
        }
    }

    private func runMonteCarloInnerAnalysis(_ analysis: ParsedAnalysisCommand, lowered: LoweredCircuit,
        options: SPICEAnalysisOptions, nodeVoltages: SourceNodeVoltages,
        cancellation: CancellationToken) async throws -> WaveformData {
        let stage = try monteCarloStage(analysis)
        let circuit = try prepareNative(lowered.circuit, options: options, analysis: stage, nodeVoltages: nodeVoltages)
        let plan = circuit.plan
        let solver = SparseLUSolver()
        switch analysis {
        case .op:
            let completedRun = try await DCAnalysis(config: options.convergence, nodeInitialGuess: nodeVoltages.guesses).run(
                circuit: consume circuit,
                solver: solver,
                observer: nil,
                cancellation: cancellation
            )
            defer { withExtendedLifetime(completedRun) {} }
            let result = completedRun.result
            return WaveformData.from(
                dcResult: result,
                topology: plan.topology.circuitTopology,
                title: "Operating Point"
            )
        case .transient(let spec):
            let completedRun = try await TransientAnalysis(
                config: try transientConfig(from: spec, options: options, nodeVoltages: nodeVoltages),
                convergenceConfig: options.convergence
            ).run(
                circuit: consume circuit,
                solver: solver,
                observer: nil,
                cancellation: cancellation
            )
            defer { withExtendedLifetime(completedRun) {} }
            let result = completedRun.result
            return try WaveformData.from(
                transientResult: result,
                topology: plan.topology.circuitTopology,
                title: "Transient"
            )
        case .ac(let spec):
            let completedRun = try await ACAnalysis(
                sweep: try frequencySweep(from: spec),
                dcConfig: options.convergence
            ).run(
                circuit: consume circuit,
                solver: solver,
                observer: nil,
                cancellation: cancellation
            )
            defer { withExtendedLifetime(completedRun) {} }
            let result = completedRun.result
            return WaveformData.from(
                acResult: result,
                topology: plan.topology.circuitTopology,
                title: "AC"
            )
        case .dc(let spec):
            guard spec.source2 == nil else {
                throw EngineError.unsupportedAnalysis(".mc nested .dc sweeps")
            }
            let start = try requiredNumeric(spec.startValue, label: ".mc .dc start value")
            let stop = try requiredNumeric(spec.stopValue, label: ".mc .dc stop value")
            let step = try requiredNumeric(spec.stepValue, label: ".mc .dc step value")
            guard step != 0, step.isFinite else {
                throw EngineError.unsupportedAnalysis(".mc .dc without a finite non-zero step value")
            }
            let values = strideInclusive(from: start, through: stop, by: step)
            guard !values.isEmpty else {
                throw EngineError.unsupportedAnalysis(".mc .dc sweep produced no points")
            }
            let sourceName = try validatedSweepSource(spec.source, in: plan, label: ".mc .dc")
            let completedSweep = try await DCAnalysis(config: options.convergence, nodeInitialGuess: nodeVoltages.guesses).runSweep(
                circuit: consume circuit, source: sourceName, values: values,
                solver: solver, observer: nil, cancellation: cancellation)
            defer { withExtendedLifetime(completedSweep) {} }
            let sweepResult = completedSweep.result
            return WaveformData.from(
                sweepResult: sweepResult,
                topology: plan.topology.circuitTopology,
                title: "DC Sweep"
            )
        default:
            throw EngineError.unsupportedAnalysis(".mc inner \(analysis)")
        }
    }

    private func frequencySweep(from spec: NoiseAnalysisSpec) throws -> FrequencySweep {
        let start = try requiredNumeric(spec.startFrequency, label: ".noise start frequency")
        let stop = try requiredNumeric(spec.stopFrequency, label: ".noise stop frequency")
        guard start > 0, stop > 0, start.isFinite, stop.isFinite else {
            throw EngineError.unsupportedAnalysis(".noise requires positive finite start and stop frequencies")
        }
        guard spec.numberOfPoints > 0 else {
            throw EngineError.unsupportedAnalysis(".noise requires at least one point")
        }
        switch spec.scaleType {
        case .decade:
            return .decade(start: start, stop: stop, pointsPerDecade: spec.numberOfPoints)
        case .octave:
            return .octave(start: start, stop: stop, pointsPerOctave: spec.numberOfPoints)
        case .linear:
            return .linear(start: start, stop: stop, points: spec.numberOfPoints)
        }
    }

    private func frequencySweep(from spec: ACAnalysisSpec) throws -> FrequencySweep {
        let start = try requiredNumeric(spec.startFrequency, label: ".ac start frequency")
        let stop = try requiredNumeric(spec.stopFrequency, label: ".ac stop frequency")
        guard start > 0, stop > 0, start.isFinite, stop.isFinite else {
            throw EngineError.unsupportedAnalysis(".ac requires positive finite start and stop frequencies")
        }
        guard spec.numberOfPoints > 0 else {
            throw EngineError.unsupportedAnalysis(".ac requires at least one point")
        }
        switch spec.scaleType {
        case .decade:
            return .decade(start: start, stop: stop, pointsPerDecade: spec.numberOfPoints)
        case .octave:
            return .octave(start: start, stop: stop, pointsPerOctave: spec.numberOfPoints)
        case .linear:
            return .linear(start: start, stop: stop, points: spec.numberOfPoints)
        }
    }

    private func outputNode(from variable: String, in plan: ExecutionPlan, label: String) throws -> Node {
        let trimmed = variable.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("V("), trimmed.hasSuffix(")") else {
            throw EngineError.unsupportedAnalysis("\(label) must be a node voltage")
        }
        let inner = String(trimmed.dropFirst(2).dropLast())
        let parts = inner.split(separator: ",").map {
            String($0).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let nodeName = parts.first, !nodeName.isEmpty else {
            throw EngineError.unsupportedAnalysis("\(label) is missing a node")
        }
        if parts.count > 1 {
            try requireGroundReference(parts[1], label: "\(label) reference node")
        }
        return try node(named: nodeName, in: plan)
    }

    private func node(named name: String, in plan: ExecutionPlan) throws -> Node {
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if isGroundName(normalized) {
            return .ground
        }
        if let node = plan.ir.nodeNames.first(where: {
            $0.value.caseInsensitiveCompare(normalized) == .orderedSame
        })?.key {
            return node
        }
        if let id = Int(normalized) {
            let node = Node(id: id)
            if plan.ir.nodes.contains(node) {
                return node
            }
        }
        throw EngineError.unsupportedAnalysis("unknown node '\(name)'")
    }

    private func requireGroundReference(_ reference: String?, label: String) throws {
        guard let reference else {
            return
        }
        try requireGroundReference(reference, label: label)
    }

    private func requireGroundReference(_ reference: String, label: String) throws {
        guard isGroundName(reference) else {
            throw EngineError.unsupportedAnalysis("\(label) must be ground")
        }
    }

    private func isGroundName(_ name: String) -> Bool {
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized == "0" || normalized == "gnd" || normalized == "ground"
    }

    private func validatedSweepSource(
        _ source: String,
        in plan: ExecutionPlan,
        label: String
    ) throws -> String {
        let matches = plan.ir.instances.filter {
            $0.name.caseInsensitiveCompare(source) == .orderedSame
        }
        let availableSources = plan.ir.instances
            .filter { $0.typeName == "vsource" || $0.typeName == "isource" }
            .map(\.name)
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        let availableSourceList = availableSources.isEmpty ? "none" : availableSources.joined(separator: ", ")
        guard let match = matches.first else {
            throw EngineError.unsupportedAnalysis(
                "\(label) source \(source) did not match any independent source; available sources: \(availableSourceList)"
            )
        }
        guard matches.count == 1 else {
            throw EngineError.unsupportedAnalysis(
                "\(label) source \(source) matched multiple devices; available sources: \(availableSourceList)"
            )
        }
        guard match.typeName == "vsource" || match.typeName == "isource" else {
            throw EngineError.unsupportedAnalysis(
                "\(label) source \(source) resolved to unsupported device type \(match.typeName); sweep source must be an independent voltage or current source"
            )
        }
        return match.name
    }

    private func strideInclusive(from start: Double, through stop: Double, by step: Double) -> [Double] {
        var values: [Double] = []
        var current = start
        if step > 0 {
            while current <= stop + step * 0.5 {
                values.append(current)
                current += step
            }
        } else {
            while current >= stop + step * 0.5 {
                values.append(current)
                current += step
            }
        }
        return values
    }

}
