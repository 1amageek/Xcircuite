import PhysicalInverterTestSupport
import CoreSpice
import CoreSpiceIO
import CryptoKit
import Foundation

/// Retained CPU analytical evidence for the unchanged sample-process INV, never a foundry library.
package struct PhysicalInverterCharacterizationFixture: Sendable {
    package enum Failure: Error, Equatable {
        case invalidPolicy
        case missingImplementationIdentity
        case masterMismatch(String)
        case missingDescriptor(String)
        case wrongCircuit(String)
        case missingStatistics
        case ambiguousCrossing(String)
        case invalidMeasurement
        case integrity(String)
        case outputAlreadyExists
        case byteBudget
        case cleanup(original: String, cleanup: String)
    }

    package enum Edge: String, Codable, CaseIterable, Sendable { case rising, falling }

    package struct Policy: Codable, Sendable {
        package var slews = [0.3e-9, 0.6e-9]
        package var loads = [50e-15, 100e-15]
        package var stopTime = 4e-9
        package var delay = 0.5e-9
        package var maxTimeStep = 2e-12
        package var lowFraction = 0.2
        package var highFraction = 0.8
        package var midpointFraction = 0.5
        package var sourceByteLimit = 16_384
        package var artifactByteLimit = 8_388_608
        package var limits = TransientExecutionLimits(maximumAcceptedSteps: 20_000,
            maximumSolveAttempts: 40_000, maximumNewtonIterations: 200_000,
            maximumSavedScalars: 200_000, maximumMatrixDimension: 8,
            maximumWorkUnits: 200_000_000, maximumBreakpoints: 8)

        // These numerical settings are explicit analytical-fixture choices, not process data.
        package var numericalSettings: [String: Double] = [
            "voltage": 3.3, "temperatureKelvin": 300.15, "abstol": 1e-12,
            "reltol": 1e-3, "vntol": 1e-4, "gmin": 1e-6,
            "maxIterations": 200, "minDamping": 0.1, "opticalPowerTolerance": 1e-9,
            "minTimeStep": 1e-18, "lteTolerance": 0.5, "maxTimeStepReductions": 30,
            "shrinkFactor": 0.5, "gminSteppingThreshold": 5,
            "initialGmin": 1e-3, "finalGmin": 1e-12, "gminReductionFactor": 10,
            "gminMaxSteps": 5, "loweringExpansionDepth": 4, "randomSeed": 1
        ]

        package init() {}

        func validate() throws {
            guard slews.count == 2, loads.count == 2,
                  slews.allSatisfy({ $0.isFinite && $0 > 0 }),
                  loads.allSatisfy({ $0.isFinite && $0 > 0 }),
                  slews[0] < slews[1], loads[0] < loads[1],
                  stopTime.isFinite, stopTime > 0, delay.isFinite, delay > 0,
                  maxTimeStep.isFinite, maxTimeStep > 0,
                  lowFraction == 0.2, midpointFraction == 0.5, highFraction == 0.8,
                  sourceByteLimit > 0, artifactByteLimit > 0,
                  delay + slews[1] / (highFraction - lowFraction) < stopTime,
                  numericalSettings == Policy().numericalSettings else { throw Failure.invalidPolicy }
            try limits.validate()
        }
    }

    package struct Run: Codable, Sendable {
        package let id: String
        package let edge: Edge
        package let slewIndex: Int
        package let loadIndex: Int
        package let requestedSlew: Double
        package let load: Double
        package let inputSlew: Double
        package let inputCrossing: Double
        package let outputCrossing: Double
        package let delay: Double
        package let transition: Double
        package let statistics: TransientExecutionStatistics
        /// Preparation, solve and measurement time; artifact serialization is measured by the test runner.
        package let wallSeconds: Double
    }

    package struct Manifest: Codable, Sendable {
        package let schema: String
        package let scope: String
        package let cell: String
        package let ports: [String]
        package let coreSpiceSourceRevision: String
        package let backend: String
        package let area: Double
        package let policy: Policy
        package let masterDigests: [String: String]
        package let semanticDigest: String
        package let runs: [Run]
        package let files: [String: String]
    }

    static let modelSource = """
    * CoreSpice C16 analytical Level1 test law; not a foundry or production model.
    .model nmos NMOS (LEVEL=1 VTO=0.7 KP=1.1e-4 GAMMA=0 PHI=0.6 LAMBDA=0 TOX=0 CGSO=0 CGDO=0 CGBO=0 CJ=0 CJSW=0 MJ=0.5 MJSW=0.33 PB=0.8)
    .model pmos PMOS (LEVEL=1 VTO=-0.7 KP=5e-5 GAMMA=0 PHI=0.6 LAMBDA=0 TOX=0 CGSO=0 CGDO=0 CGBO=0 CJ=0 CJSW=0 MJ=0.5 MJSW=0.33 PB=0.8)
    """

    package static func implementationIdentity() throws -> String {
        guard let revision = ProcessInfo.processInfo.environment["LSI_CHARACTERIZATION_CORESPICE_REVISION"],
              revision.count == 40, revision.allSatisfy({ $0.isHexDigit }) else {
            throw Failure.missingImplementationIdentity
        }
        return revision
    }

    package static func characterize(masterRoot: URL, baseline: PhysicalInverterMasterFixture,
        destination: URL, coreSpiceSourceRevision: String, policy: Policy = Policy(),
        cancellation: CancellationToken = CancellationToken(),
        onStepAccepted: (@Sendable (Double, [Double]) -> Void)? = nil) async throws -> Manifest {
        try policy.validate()
        guard coreSpiceSourceRevision.count == 40,
              coreSpiceSourceRevision.allSatisfy({ $0.isHexDigit }) else { throw Failure.missingImplementationIdentity }
        guard !FileManager.default.fileExists(atPath: destination.path) else { throw Failure.outputAlreadyExists }
        try verifyMaster(at: masterRoot, baseline: baseline)
        let master = try String(contentsOf: masterRoot.appending(path: "master.spice"), encoding: .utf8)
        let stage = destination.deletingLastPathComponent().appending(path: ".characterization-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
        do {
            var files: [String: String] = [:]
            var retainedBytes = 0
            func retain(_ bytes: Data, path: String) throws {
                let (sum, overflow) = retainedBytes.addingReportingOverflow(bytes.count)
                guard !overflow, sum <= policy.artifactByteLimit else { throw Failure.byteBudget }
                try bytes.write(to: stage.appending(path: path), options: .atomic)
                files[path] = digest(bytes)
                retainedBytes = sum
            }
            try retain(Data(master.utf8), path: "master.spice")
            try retain(Data(modelSource.utf8), path: "analytical-models.spice")
            var runs: [Run] = []
            for edge in Edge.allCases {
                for slewIndex in policy.slews.indices {
                    for loadIndex in policy.loads.indices {
                        try checkCancellation(cancellation)
                        let id = "\(edge.rawValue)-s\(slewIndex)-c\(loadIndex)"
                        let source = try await deck(master: master, edge: edge, slew: policy.slews[slewIndex],
                                          load: policy.loads[loadIndex], policy: policy)
                        guard source.utf8.count <= policy.sourceByteLimit else { throw Failure.byteBudget }
                        try retain(Data(source.utf8), path: "\(id).spice")
                        let (run, waveform) = try await simulate(source: source, id: id, edge: edge,
                            slewIndex: slewIndex, loadIndex: loadIndex, policy: policy, cancellation: cancellation, onStepAccepted: onStepAccepted)
                        let export = try await CSVExporter().export(waveform, to: .memory,
                            configuration: .highPrecision)
                        guard export.success, let bytes = export.data else { throw Failure.integrity("waveform export") }
                        try retain(bytes, path: "\(id).csv")
                        try retain(try encode(run), path: "\(id).json")
                        runs.append(run)
                    }
                }
            }
            try checkCancellation(cancellation)
            try verifyMaster(at: masterRoot, baseline: baseline)
            try retain(Data(try liberty(runs: runs, policy: policy, area: baseline.size.width * baseline.size.height).utf8),
                       path: "INV.lib")
            let area = baseline.size.width * baseline.size.height
            let semantic = try semanticIdentity(policy: policy, masterDigests: baseline.contentDigests,
                revision: coreSpiceSourceRevision, area: area)
            let manifest = Manifest(schema: "analytic-level1-inverter-characterization-v1",
                scope: "nonproduction-analytical-fixture-nominal", cell: "INV",
                ports: ["in", "out", "vdd", "vss"], coreSpiceSourceRevision: coreSpiceSourceRevision,
                backend: "CoreSpice Level1 / SparseLUSolver / native CPU", area: area,
                policy: policy, masterDigests: baseline.contentDigests, semanticDigest: semantic,
                runs: runs, files: files)
            let manifestBytes = try encode(manifest)
            guard retainedBytes + manifestBytes.count <= policy.artifactByteLimit else { throw Failure.byteBudget }
            try manifestBytes.write(to: stage.appending(path: "manifest.json"), options: .atomic)
            _ = try validateRetained(at: stage)
            try checkCancellation(cancellation)
            try FileManager.default.moveItem(at: stage, to: destination)
            return manifest
        } catch {
            let original = error
            do { try FileManager.default.removeItem(at: stage) }
            catch { throw Failure.cleanup(original: String(describing: original), cleanup: String(describing: error)) }
            throw original
        }
    }

    package static func representative(masterRoot: URL, policy: Policy = Policy(),
        cancellation: CancellationToken = CancellationToken()) async throws -> Run {
        try policy.validate()
        let master = try String(contentsOf: masterRoot.appending(path: "master.spice"), encoding: .utf8)
        let source = try await deck(master: master, edge: .rising, slew: policy.slews[0], load: policy.loads[0], policy: policy)
        return try await simulate(source: source, id: "representative", edge: .rising,
            slewIndex: 0, loadIndex: 0, policy: policy, cancellation: cancellation).0
    }

    static func deck(master: String, edge: Edge, slew: Double, load: Double, policy: Policy) async throws -> String {
        let start = edge == .rising ? 0.0 : 3.3
        let end = edge == .rising ? 3.3 : 0.0
        let rampEnd = policy.delay + slew / (policy.highFraction - policy.lowFraction)
        let source = """
        Nonproduction analytical INV characterization
        \(modelSource)
        \(master)
        VDD vdd 0 3.3
        VIN in 0 PWL(0 \(start) \(policy.delay) \(start) \(rampEnd) \(end) \(policy.stopTime) \(end))
        XINV in out vdd 0 INV
        CL out 0 \(load)
        .end
        """
        let parsed = try await SPICEIO.parse(source).get()
        guard let inverter = parsed.subcircuits.first(where: { $0.name.caseInsensitiveCompare("INV") == .orderedSame }),
              inverter.body.components.count == 2,
              inverter.body.components.allSatisfy({ $0.type == .mosfet }) else {
            throw Failure.wrongCircuit("deck.inv-shape: expected INV with two MOS declarations")
        }
        var lines = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        for component in inverter.body.components {
            guard let location = component.location, location.line > 0,
                  lines.indices.contains(location.line - 1),
                  lines[location.line - 1].split(whereSeparator: { $0.isWhitespace }).first?.lowercased() == component.name.lowercased(),
                  ["ad", "as", "pd", "ps"].allSatisfy({ component.parameters[$0] == nil }) else {
                throw Failure.wrongCircuit("deck.source-coordinate: could not attach four explicit geometry zeros to " + component.name)
            }
            lines[location.line - 1] += " AD=0 AS=0 PD=0 PS=0"
        }
        return lines.joined(separator: "\n")
    }

    static func simulate(source: String, id: String, edge: Edge, slewIndex: Int, loadIndex: Int,
        policy: Policy, cancellation: CancellationToken,
        onStepAccepted: (@Sendable (Double, [Double]) -> Void)? = nil) async throws -> (Run, WaveformData) {
        try checkCancellation(cancellation)
        let clock = ContinuousClock()
        let start = clock.now
        let loaded = try await SPICEDeckLoader.load(source: source)
        let resolutionLimits = try MOSResolutionLimits(maximumRetainedBytes: 4 * 1024 * 1024,
            maximumDiagnosticBytes: 65536, maximumScopeDepth: 4, maximumSymbols: 4096,
            maximumScopes: 64, maximumInvocations: 64, maximumInvocationBindings: 4096,
            maximumDeclarations: 64, maximumPrograms: 4096, maximumBindings: 4096,
            maximumFunctions: 64, maximumFunctionDepth: 4, maximumExpressionNodes: 4096,
            maximumExpressionDepth: 32, maximumCandidates: 64, maximumCacheEntries: 4096,
            maximumEvaluationSteps: 1000000)
        let lowered = try SPICEIO.lower(loaded.netlist, profile: .pinnedNgspiceNormalV1,
            seed: 1, limits: resolutionLimits, temperaturePolicy: .standard)
        defer { withExtendedLifetime(lowered) {} }
        let ir = lowered.circuit
        let mos = ir.instances.filter { $0.typeName == "nmos_l1" || $0.typeName == "pmos_l1" }
        guard mos.count == 2, ir.instances.count == 5,
              mos.allSatisfy({ instance in
                  guard case .resolved(let resolved) = instance.mos,
                        let w = resolved.normalizedGeometry.width, let l = resolved.normalizedGeometry.length else { return false }
                  return abs(w - 2e-6) <= 2e-6 * Double.ulpOfOne && abs(l - 0.18e-6) <= 0.18e-6 * Double.ulpOfOne
                      && resolved.normalizedGeometry.drainArea == 0 && resolved.normalizedGeometry.sourceArea == 0
                      && resolved.normalizedGeometry.drainPerimeter == 0 && resolved.normalizedGeometry.sourcePerimeter == 0
              }) else {
            throw Failure.wrongCircuit("lowered.geometry-count: expected two Level1 MOS and five devices with W=2u L=0.18u and AD/AS/PD/PS=0; actual device types: "
                + ir.instances.map(\.typeName).joined(separator: ","))
        }
        let resources = try SPICESimulationResources(maximumLiveBytes: 128 * 1024 * 1024,
            maximumTemporaryBytes: 128 * 1024 * 1024, maximumWorkUnits: 200000000,
            maximumHashedBytes: 4 * 1024 * 1024)
        let preparationLimits = try MOSPreparationLimits(maximumRetainedBytes: 1024 * 1024,
            maximumTemporaryBytes: 1024 * 1024, maximumDiagnosticBytes: 65536,
            maximumWorkUnits: 1000000)
        let conditions = try MOSPreparationConditions(ambientKelvin: 300.15, nominalKelvin: 300.15,
            analysisCapabilities: [.dc, .transient])
        let limits = SPICENativeExecutionLimits(maximumDeviceCount: 5, maximumMatrixDimension: 8,
            maximumAllocationBytes: 128 * 1024 * 1024, mosPreparationLimits: preparationLimits,
            mosPreparationConditions: conditions)
        let circuit: PreparedNativeCircuit
        do {
            circuit = try NativeCircuitPreparer().prepare(ir: ir, registry: .standard(),
                operatingConditions: .init(temperatureKelvin: 300.15), limits: limits,
                numericalLimits: policy.limits, resources: resources)
        } catch SPICENativePreparationError.resource(let cause as TransientExecutionError) {
            throw cause
        }
        let plan = circuit.plan
        let config = TransientConfig(stopTime: policy.stopTime, executionLimits: policy.limits,
            maxTimeStep: policy.maxTimeStep, initialTimeStep: policy.maxTimeStep,
            minTimeStep: 1e-18, preferredMethod: .backwardEuler, lteTolerance: 0.5,
            maxTimeStepReductions: 30, shrinkFactor: 0.5, useInitialConditions: false,
            gminSteppingThreshold: 5,
            gminStepping: GminStepping(initialGmin: 1e-3, finalGmin: 1e-12, reductionFactor: 10, maxSteps: 5))
        let convergence = ConvergenceConfig(abstol: 1e-12, reltol: 1e-3, vntol: 1e-4,
            maxIterations: 200, gmin: 1e-6, minDamping: 0.1, opticalPowerTolerance: 1e-9)
        let analysis = TransientAnalysis(config: config, convergenceConfig: convergence,
            onStepAccepted: onStepAccepted)
        let completedRun: NativeCircuitRun<TransientResult>
        do {
            completedRun = try await analysis.run(circuit: consume circuit,
                solver: SparseLUSolver(), observer: nil, cancellation: cancellation)
        } catch SPICENativeExecutionError.cancelled {
            throw AnalysisError.cancelled
        } catch SPICENativeExecutionError.numerical(let cause as TransientExecutionError) {
            throw cause
        }
        defer { withExtendedLifetime(completedRun) {} }
        let result = completedRun.result
        try checkCancellation(cancellation)
        guard let statistics = result.executionStatistics else { throw Failure.missingStatistics }
        let waveform = try WaveformData.checkedFrom(transientResult: result, topology: plan.topology.circuitTopology)
        let measured = try measurements(waveform: waveform, edge: edge, policy: policy)
        let duration = start.duration(to: clock.now).components
        let seconds = Double(duration.seconds) + Double(duration.attoseconds) * 1e-18
        return (Run(id: id, edge: edge, slewIndex: slewIndex, loadIndex: loadIndex,
            requestedSlew: policy.slews[slewIndex], load: policy.loads[loadIndex], inputSlew: measured.inputSlew,
            inputCrossing: measured.inputCrossing, outputCrossing: measured.outputCrossing,
            delay: measured.outputCrossing - measured.inputCrossing, transition: measured.transition,
            statistics: statistics, wallSeconds: seconds), waveform)
    }

    package static func measurements(waveform: WaveformData, edge: Edge, policy: Policy) throws
        -> (inputSlew: Double, inputCrossing: Double, outputCrossing: Double, transition: Double) {
        let evaluator = SPICEMeasureEvaluator()
        let low = 3.3 * policy.lowFraction
        let high = 3.3 * policy.highFraction
        func evaluate(_ type: MeasureType) throws -> Double {
            try evaluator.evaluate(measure: MeasureSpec(analysisType: .transient,
                resultName: "fixture", measureType: type), waveform: waveform).value
        }
        func crossing(_ node: String, rising: Bool) throws -> Double {
            try uniqueCrossing(waveform: waveform, node: node, threshold: 3.3 * policy.midpointFraction, rising: rising)
            return try evaluate(.when(condition: .binaryOperation(rising ? .greaterThan : .lessThan,
                .identifier(node), .literal(3.3 * policy.midpointFraction)), target: nil))
        }
        let input = OutputVariable.voltage(node: "in", reference: nil)
        let output = OutputVariable.voltage(node: "out", reference: nil)
        let inputSlew = try evaluate(edge == .rising ? .riseTime(variable: input, lowThreshold: low, highThreshold: high)
            : .fallTime(variable: input, highThreshold: high, lowThreshold: low))
        let transition = try evaluate(edge == .rising ? .fallTime(variable: output, highThreshold: high, lowThreshold: low)
            : .riseTime(variable: output, lowThreshold: low, highThreshold: high))
        let inTime = try crossing("in", rising: edge == .rising)
        let outTime = try crossing("out", rising: edge == .falling)
        guard inputSlew.isFinite, inputSlew > 0, transition.isFinite, transition > 0,
              inTime.isFinite, outTime.isFinite else { throw Failure.invalidMeasurement }
        return (inputSlew, inTime, outTime, transition)
    }

    private static func uniqueCrossing(waveform: WaveformData, node: String, threshold: Double, rising: Bool) throws {
        guard let variable = waveform.variables.first(where: { $0.name.lowercased() == "v(\(node))" }) else {
            throw Failure.ambiguousCrossing(node)
        }
        var previousSide: Bool?
        var count = 0
        for index in 0..<waveform.pointCount {
            guard let value = waveform.realValue(variable: variable.index, point: index), value.isFinite else {
                throw Failure.invalidMeasurement
            }
            if value == threshold { continue }
            let side = value > threshold
            if let previousSide, side != previousSide {
                guard side == rising else { throw Failure.ambiguousCrossing(node) }
                count += 1
            }
            previousSide = side
        }
        guard count == 1 else { throw Failure.ambiguousCrossing(node) }
    }

    static func liberty(runs: [Run], policy: Policy, area: Double) throws -> String {
        guard runs.count == 8 else { throw Failure.invalidMeasurement }
        func selected(_ edge: Edge, _ slew: Int, _ load: Int) throws -> Run {
            let matches = runs.filter { $0.edge == edge && $0.slewIndex == slew && $0.loadIndex == load }
            guard matches.count == 1, let run = matches.first else { throw Failure.invalidMeasurement }
            return run
        }
        func table(_ name: String, edge: Edge, transition: Bool) throws -> String {
            // Ideal source slew is measured for each polarity; both load runs must agree.
            var axes: [Double] = []
            var rows: [String] = []
            for s in 0..<2 {
                let a = try selected(edge, s, 0), b = try selected(edge, s, 1)
                guard abs(a.inputSlew - b.inputSlew) <= policy.maxTimeStep else { throw Failure.invalidMeasurement }
                axes.append(a.inputSlew * 1e9)
                rows.append("\"\((transition ? a.transition : a.delay) * 1e9), \((transition ? b.transition : b.delay) * 1e9)\"")
            }
            return "\(name)(fixture_slew_load) { index_1(\"\(axes[0]), \(axes[1])\"); index_2(\"\(policy.loads[0] * 1e12), \(policy.loads[1] * 1e12)\"); values(\(rows.joined(separator: ", "))); }"
        }
        return """
        /* Nonproduction analytical sample-process INV; CoreSpice C16 Level1 test coefficients. */
        library(fixture_analytic_nominal) {
          delay_model : table_lookup;
          time_unit : "1ns";
          voltage_unit : "1V";
          current_unit : "1mA";
          leakage_power_unit : "1nW";
          capacitive_load_unit(1,pf);
          nom_voltage : 3.3;
          nom_temperature : 27;
          nom_process : 1;
          input_threshold_pct_rise : 50;
          input_threshold_pct_fall : 50;
          output_threshold_pct_rise : 50;
          output_threshold_pct_fall : 50;
          slew_lower_threshold_pct_rise : 20;
          slew_upper_threshold_pct_rise : 80;
          slew_lower_threshold_pct_fall : 20;
          slew_upper_threshold_pct_fall : 80;
          operating_conditions(fixture_nominal) { process : 1; voltage : 3.3; temperature : 27; }
          default_operating_conditions : fixture_nominal;
          lu_table_template(fixture_slew_load) { variable_1 : input_net_transition; variable_2 : total_output_net_capacitance; }
          cell(INV) {
            area : \(area);
            pg_pin(vdd) { voltage_name : vdd; pg_type : primary_power; }
            pg_pin(vss) { voltage_name : vss; pg_type : primary_ground; }
            pin(in) { direction : input; capacitance : 0; related_power_pin : vdd; related_ground_pin : vss; }
            pin(out) {
              direction : output;
              function : "!in";
              related_power_pin : vdd;
              related_ground_pin : vss;
              timing() {
                related_pin : "in";
                timing_sense : negative_unate;
                timing_type : combinational;
                \(try table("cell_rise", edge: .falling, transition: false))
                \(try table("cell_fall", edge: .rising, transition: false))
                \(try table("rise_transition", edge: .falling, transition: true))
                \(try table("fall_transition", edge: .rising, transition: true))
              }
            }
          }
        }
        """
    }

    package static func validateRetained(at root: URL) throws -> Manifest {
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: root.appending(path: "manifest.json")))
        guard manifest.schema == "analytic-level1-inverter-characterization-v1",
              manifest.scope == "nonproduction-analytical-fixture-nominal", manifest.runs.count == 8,
              manifest.ports == ["in", "out", "vdd", "vss"], manifest.cell == "INV" else { throw Failure.integrity("manifest") }
        try manifest.policy.validate()
        let expectedIDs = Set(Edge.allCases.flatMap { edge in
            (0..<2).flatMap { s in (0..<2).map { c in "\(edge.rawValue)-s\(s)-c\(c)" } }
        })
        guard Set(manifest.runs.map(\.id)) == expectedIDs else { throw Failure.integrity("run coverage") }
        guard manifest.semanticDigest == (try semanticIdentity(policy: manifest.policy,
            masterDigests: manifest.masterDigests, revision: manifest.coreSpiceSourceRevision, area: manifest.area)) else {
            throw Failure.integrity("semantic identity")
        }
        for run in manifest.runs {
            guard try encode(run) == Data(contentsOf: root.appending(path: "\(run.id).json")) else {
                throw Failure.integrity("run measurements")
            }
        }
        guard try Data(contentsOf: root.appending(path: "INV.lib")) == Data(liberty(runs: manifest.runs,
            policy: manifest.policy, area: manifest.area).utf8) else { throw Failure.integrity("table correspondence") }
        for (path, expected) in manifest.files {
            guard !path.contains("/"), !path.contains(".."),
                  digest(try Data(contentsOf: root.appending(path: path))) == expected else { throw Failure.integrity(path) }
        }
        guard manifest.files.count == 27, manifest.files["INV.lib"] != nil,
              manifest.files["master.spice"] == manifest.masterDigests["master.spice"],
              manifest.files["analytical-models.spice"] == digest(Data(modelSource.utf8)) else { throw Failure.integrity("coverage") }
        return manifest
    }

    private static func semanticIdentity(policy: Policy, masterDigests: [String: String], revision: String, area: Double) throws -> String {
        struct SemanticInput: Encodable {
            let modelDigest: String
            let masterDigests: [String: String]
            let coreSpiceSourceRevision: String
            let policy: Policy
            let area: Double
            let contract: String
        }
        return digest(try encode(SemanticInput(modelDigest: digest(Data(modelSource.utf8)),
            masterDigests: masterDigests, coreSpiceSourceRevision: revision, policy: policy, area: area,
            contract: "analytic-level1-inverter-characterization-v1")))
    }

    private static func verifyMaster(at root: URL, baseline: PhysicalInverterMasterFixture) throws {
        guard baseline.ports.keys.sorted() == ["in", "out", "vdd", "vss"] else {
            throw Failure.wrongCircuit("baseline.ports: expected in,out,vdd,vss")
        }
        for (path, expected) in baseline.contentDigests {
            guard digest(try Data(contentsOf: root.appending(path: path))) == expected else { throw Failure.masterMismatch(path) }
        }
    }

    static func checkCancellation(_ token: CancellationToken) throws {
        if token.isCancelled || Task.isCancelled { throw AnalysisError.cancelled }
    }

    package static func digest(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    package static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try encoder.encode(value)
    }
}
