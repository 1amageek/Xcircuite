import CircuiteFoundation
import DesignFlowKernel
import Foundation
import LogicEngineCore
import LogicEngineRuntime
import LogicKernelCore
import LogicEvidence
import STAEngine
import Testing
import TimingCore
import ToolQualification
@testable import Xcircuite

@Suite("LogicEngine flow stage executors")
struct LogicEngineFlowStageExecutorTests {
    @Test("evidence validation blocks release without process evidence", .timeLimit(.minutes(1)))
    func evidenceValidationRequiresProcessEvidence() async throws {
        let root = try makeRoot(name: "logic-evidence-validation-stage")
        defer { removeRoot(root) }
        let report = LogicEvidenceReport(
            suiteID: "validation-suite",
            implementationID: "native-logic-engine",
            implementationVersion: "1",
            state: .oracleCorrelated,
            evaluations: [LogicEvidenceCaseEvaluation(
                caseID: "case",
                observedStatus: .completed,
                observedDiagnosticCodes: [],
                observedArtifactIDs: ["logic-report"],
                mismatches: []
            )],
            blockers: ["process_qualification_required"],
            oracleCorrelation: LogicEvidenceOracleCorrelationReport(
                suiteID: "validation-suite",
                nativeImplementationID: "native-logic-engine",
                oracleImplementationID: "reference-oracle",
                matchedCaseIDs: ["case"]
            )
        )
        let reportReference = try writeJSON(
            report,
            name: "logic-evidence-validation-report.json",
            root: root,
            kind: .report
        )
        let context = try await makeContext(root: root, runID: "logic-evidence-validation-stage")
        let result = try await LogicEvidenceValidationFlowStageExecutor(
            reportInput: .path(reportReference.path)
        ).execute(
            stage: FlowStageDefinition(stageID: "logic.evidence-validation", displayName: "Logic evidence validation"),
            context: context
        )

        #expect(result.status == .blocked)
        #expect(
            result.diagnostics.contains { $0.code == "LOGIC_EVIDENCE_VALIDATION_PROCESS_REQUIRED" },
            "Diagnostics: \(result.diagnostics)"
        )
        #expect(result.artifacts.contains { $0.artifactID == "logic-evidence-validation-result" })
    }

    @Test("evidence validation rejects a forged release report", .timeLimit(.minutes(1)))
    func evidenceValidationRejectsForgedReleaseReport() async throws {
        let root = try makeRoot(name: "logic-evidence-validation-forged-report")
        defer { removeRoot(root) }
        let report = LogicEvidenceReport(
            suiteID: "validation-suite",
            implementationID: "native-logic-engine",
            implementationVersion: "1",
            state: .oracleCorrelated,
            evaluations: [LogicEvidenceCaseEvaluation(
                caseID: "case",
                observedStatus: .completed,
                observedDiagnosticCodes: [],
                observedArtifactIDs: ["logic-report"],
                mismatches: []
            )]
        )
        let reportReference = try writeJSON(
            report,
            name: "forged-logic-evidence-validation-report.json",
            root: root,
            kind: .report
        )
        let context = try await makeContext(root: root, runID: "logic-evidence-validation-forged-report")
        let result = try await LogicEvidenceValidationFlowStageExecutor(
            reportInput: .path(reportReference.path)
        ).execute(
            stage: FlowStageDefinition(stageID: "logic.evidence-validation", displayName: "Logic evidence validation"),
            context: context
        )

        #expect(result.status == .failed)
        #expect(result.diagnostics.contains { $0.code == "LOGIC_EVIDENCE_VALIDATION_ARTIFACT_INVALID" })
    }

    @Test("source simulation persists exact observations and signed extension", .timeLimit(.minutes(1)), arguments: [false, true])
    func sourceSimulationStageExecutor(signed: Bool) async throws {
        let root = try makeRoot(name: "logic-source-simulation-stage")
        defer { removeRoot(root) }
        let sourceText = signed
            ? "module top(input logic signed [3:0] a,input logic signed [1:0] b,output logic signed [3:0] y);assign y=a+b;endmodule"
            : "module top(input a,b,output y);assign y=a&b;endmodule"
        let sourceURL = root.appending(path: "top.sv")
        try Data(sourceText.utf8).write(to: sourceURL)
        let source = try StageArtifactReferenceBuilder().reference(for: sourceURL, projectRoot: root,
            artifactID: "source", role: .input, kind: .rtl, format: .systemVerilog)
        let request = try LogicEngineRuntime.LogicSimulationRequest(runID: "source-simulation",
            sources: [.init(logicalName: "top.sv", artifact: source.logicArtifactBinding())],
            roots: ["top.sv"], top: "top",
            events: [.init(time: 1, updates: [.init(portIndex: 0, value: signed ? "1100" : "1"),
                .init(portIndex: 1, value: signed ? "11" : "1")])], limits: runtimeLimits())
        let requestBinding = try writeJSON(request, name: "simulate.json", root: root, kind: .request)
        let context = try await makeContext(root: root, runID: request.runID, retaining: [source])
        let executor = try XcircuiteFlowStageExecutorSpec.logicSimulation(.init(requestInput: .artifact(requestBinding), acceptancePolicy: .executionOnly))
            .makeExecutor(projectRoot: root)
        let result = try await executor.execute(stage: .init(stageID: "logic.simulate", displayName: "Simulation"), context: context)
        #expect(result.status == .succeeded, "\(result.diagnostics)")
        #expect(result.gates.contains { $0.status == .passed })
        let binding = try #require(result.artifacts.first { $0.logicalID == "logic-simulation-result" })
        let observation = try await context.infrastructure.loadArtifactContent(for: binding)
        let simulated = try JSONDecoder().decode(LogicEngineRuntime.LogicSimulationResult.self, from: observation)
        #expect(simulated.provenance.inputs == [source.reference])
        #expect(simulated.observations.last?.outputs.first?.value == (signed ? "1011" : "1"))
        #expect(simulated.observations.last?.time == 1)
    }

    @Test("logic stage output projection rejects missing and stale semantic IDs")
    func logicOutputProjectionRejectsIncompleteMapping() async throws {
        let root = try makeRoot(name: "logic-output-projection")
        defer { removeRoot(root) }
        let returned = try writeTextJSON(
            "{\"returned\":true}",
            name: "returned.json",
            root: root,
            kind: .report
        )
        let stale = try writeTextJSON(
            "{\"stale\":true}",
            name: "stale.json",
            root: root,
            kind: .report
        )
        let binding = try returned.logicArtifactBinding()
        let context = try await makeContext(root: root, runID: "logic-output-projection")
        let producer = try ProducerIdentity(
            kind: .engine,
            identifier: "logic-output-projection",
            version: "1.0.0"
        )

        #expect(
            throws: LogicArtifactFlowBindingError.missingLogicalID(
                artifactID: returned.reference.id.description
            )
        ) {
            try LogicEngineStageExecutionSupport().logicArtifactBindings(
                [binding],
                logicalIDsByReference: [:],
                producer: producer,
                context: context
            )
        }
        #expect(
            throws: LogicArtifactFlowBindingError.staleLogicalIDProjection(
                logicalID: "stale-output"
            )
        ) {
            try LogicEngineStageExecutionSupport().logicArtifactBindings(
                [binding],
                logicalIDsByReference: [stale.reference: "stale-output"],
                producer: producer,
                context: context
            )
        }
    }

    @Test("current flow factory executes source actual-cell synthesis, STA, replay and event simulation", .timeLimit(.minutes(1)), arguments: ["and", "inv", "alias", "zero", "one", "false", "multicycle", "max", "min"])
    func actualCellRuntimeFlow(profile: String) async throws {
        let root = try makeRoot(name: "actual-cell-flow")
        defer { removeRoot(root) }
        let runID = "actual-cell-flow"
        let limits = runtimeLimits()
        let withTiming = profile != "and"
        let exceptions = ["false": "set_false_path -to [get_ports p1_0]", "multicycle": "set_multicycle_path -setup 2 -to [get_ports p1_0]\nset_multicycle_path -hold 1 -to [get_ports p1_0]", "max": "set_max_delay 5ns -to [get_ports p1_0]", "min": "set_min_delay 1ns -to [get_ports p1_0]"]
        let expressions = ["inv": "~a", "alias": "a", "zero": "1'b0", "one": "1'b1", "false": "~a", "multicycle": "~a", "max": "~a", "min": "~a"]
        let sourceText = withTiming ? "module top(input a,output y);assign y=\(try #require(expressions[profile]));endmodule"
            : "module top(input a,b,output y);assign y=a&b;endmodule"
        try Data(sourceText.utf8).write(to: root.appending(path: "top.sv"))
        try Data("library(L){cell(AND){area:2;pin(B){direction:input;}pin(Z){direction:output;function:\"A B\";}pin(A){direction:input;}}}".utf8).write(to: root.appending(path: "cells.lib"))
        if withTiming {
            let fixture = try Data(contentsOf: #require(Bundle.module.resourceURL).appending(path: "Fixtures/LogicEngine/timing.lib"))
            let libraryText = String(decoding: fixture, as: UTF8.self).replacingOccurrences(of: "library (fixture) {",
                with: "library (fixture) { operating_conditions(typical){process:1;voltage:1.8;temperature:25;} default_operating_conditions:typical;")
            try Data(libraryText.utf8).write(to: root.appending(path: "cells.lib"))
        }
        let builder = StageArtifactReferenceBuilder()
        let source = try builder.reference(for: root.appending(path: "top.sv"), projectRoot: root,
            artifactID: "source", role: .input, kind: .rtl, format: .systemVerilog)
        let library = try builder.reference(for: root.appending(path: "cells.lib"), projectRoot: root,
            artifactID: "library", role: .input, kind: .technology, format: .liberty)
        let sourceBinding = try LogicArtifactBinding.local(reference: source.reference, fileURL: root.appending(path: "top.sv"))
        let libraryBinding = try LogicArtifactBinding.local(reference: library.reference, fileURL: root.appending(path: "cells.lib"))
        var constraints = LogicSynthesisConstraints()
        var prerequisites = [source, library]
        if withTiming {
            _ = try TimingSTAHostProcessFixture.writeManifest(to: root, libraries: ["typical": "cells.lib"])
            let timingText = """
            create_clock -name clk -period 10ns [get_ports p0_0]
            set_input_delay 1ns -clock clk [get_ports p0_0]
            set_output_delay -max 2ns -clock clk [get_ports p1_0]
            """
            let exceptionText = exceptions[profile].map { "\nset_output_delay -min 0ns -clock clk [get_ports p1_0]\n" + $0 } ?? ""
            try Data((timingText + exceptionText).utf8).write(to: root.appending(path: "constraints.sdc"))
            let sdc = try builder.reference(for: root.appending(path: "constraints.sdc"), projectRoot: root,
                artifactID: "sdc", role: .input, kind: .constraints, format: .sdc)
            let pdk = try builder.reference(for: root.appending(path: "pdk.json"), projectRoot: root,
                artifactID: "pdk", role: .input, kind: .technology, format: .json)
            constraints = .init(timing: try .init(libraries: [.init(artifact: library.timingArtifactBinding(), cornerIDs: ["typical"])],
                constraints: sdc.timingArtifactBinding(), pdkManifest: pdk.timingArtifactBinding(), processID: "fixture-process", pdkVersion: "1",
                cornerIDs: ["typical"], modeIDs: ["functional"], characterizationBindings: [.init(cornerID: "typical", conditionName: "typical")],
                minimumSetupSlack: 0, minimumHoldSlack: exceptions[profile] == nil ? nil : 0, maximumPaths: 10))
            prerequisites += [sdc, pdk]
        }
        let request = LogicEngineRuntime.LogicSynthesisRequest(runID: runID,
            sources: [.init(logicalName: "top.sv", artifact: sourceBinding)], roots: ["top.sv"], top: "top",
            library: libraryBinding, limits: limits, constraints: constraints)
        #expect(request.inputs.count == Set(request.inputs).count)
        let synthesisRequest = try writeJSON(request, name: "synth.json", root: root, kind: .request)
        let context = try await makeContext(root: root, runID: runID, retaining: prerequisites)
        let executor = try XcircuiteFlowStageExecutorSpec.logicSynthesis(.init(requestPath: "synth.json")).makeExecutor(projectRoot: root)
        let store = try #require(context.infrastructure as? XcircuiteWorkspaceStore)
        _ = try await retainTestArtifact(synthesisRequest, runID: runID, store: store, projectRoot: root)
        let synthesisClosure = [synthesisRequest.reference] + request.inputs
        let synthesisBindings = try await XcircuiteRunArtifactBindingResolver().resolve(references: synthesisClosure,
            runID: runID, infrastructure: store)
        let synthesisCandidate = XcircuiteCandidateVerificationContext(runID: runID, stageID: "logic.synthesize",
            evidenceType: "actual-cell-synthesis", candidateRevision: .init(databaseID: try .init(high: 1, low: 1), revisionID: .init(high: 1, low: 2)),
            semanticGraphDigest: synthesisRequest.reference.digest, commitReceipt: synthesisRequest.reference,
            inputDeclarations: synthesisClosure.map { .artifact($0) }, canonicalResultLogicalID: "logic-synthesis-result",
            attestationLogicalID: "synthesized-candidate", maximumArtifactByteCount: 1_048_576)
        let synthesisCandidateBinding = try await store.persistProjectArtifact(content: JSONEncoder().encode(synthesisCandidate),
            logicalID: XcircuiteCandidateVerificationContext.logicalID(for: "logic.synthesize"),
            relativePath: .init(segments: ["synthesis-candidate-context.json"]),
            descriptor: .init(role: .input, kind: .evidence, format: .json), mode: .immutable)
        let synthesisContext = context.withStageInputArtifacts([synthesisCandidateBinding] + synthesisBindings)
            .withStageExecutionAttemptID(try .init(rawValue: "synthesized-candidate-attempt"))
        let synthesisExecutor = XcircuiteCandidateAttestingFlowStageExecutor(wrapped: executor,
            producer: try .init(kind: .library, identifier: "XcircuiteTests", version: "1"))
        let result = try await synthesisExecutor.execute(stage: .init(stageID: "logic.synthesize", displayName: "Synthesis"), context: synthesisContext)
        #expect(result.artifacts.contains { $0.logicalID == "synthesized-candidate" })
        let synthesisLedger = try await store.loadRunLedger(runID: runID)
        let synthesisConsumption = try #require(synthesisLedger.artifacts.first {
            $0.logicalID == (try XcircuiteCandidateVerificationContext.consumptionLogicalID(for: "logic.synthesize"))
        })
        let synthesisConsumed = try JSONDecoder().decode(XcircuiteCandidateInputConsumption.self,
            from: await store.loadArtifactContent(for: synthesisConsumption))
        #expect(synthesisConsumed.inputArtifacts == synthesisClosure)
        #expect(result.status == .succeeded, "\(result.diagnostics)")
        let resultBinding = try #require(result.artifacts.first { $0.logicalID == "logic-synthesis-result" })
        let synthesized = try JSONDecoder().decode(LogicEngineRuntime.LogicSynthesisResult.self,
            from: await context.infrastructure.loadArtifactContent(for: resultBinding))
        #expect(synthesized.payload.instanceCount == (profile == "and" || profile == "inv" || exceptions[profile] != nil ? 1 : 0))
        #expect(synthesized.payload.area == (profile == "and" ? 2 : (profile == "inv" || exceptions[profile] != nil ? 1 : 0)))
        if withTiming {
            let timing = try #require(synthesized.payload.timingResult)
            let actual = try JSONDecoder().decode(STAExecutionResult.self,
                from: FileSystemLogicArtifactStore(rootDirectory: root).read(timing))
            if profile == "zero" || profile == "one" {
                #expect(actual.payload.worstSetupSlack == nil && actual.payload.criticalPaths.isEmpty)
                #expect(actual.payload.endpoints.allSatisfy { $0.staticValue == (profile == "zero" ? .zero : .one) && $0.staticChecks == [.setup] })
            } else if profile == "false" {
                #expect(actual.payload.worstSetupSlack == nil && actual.payload.worstHoldSlack == nil)
                #expect(actual.payload.endpoints[0].excludedChecks == [.setup, .hold])
            } else {
                let expected = profile == "alias" ? 7e-9 : profile == "multicycle" ? 16e-9 : profile == "max" ? 1e-9 : 6e-9
                #expect(abs(try #require(actual.payload.worstSetupSlack) - expected) < 1e-20)
                if profile == "min" { #expect(abs(try #require(actual.payload.worstHoldSlack) - 1e-9) < 1e-20) }
            }
        }
        for binding in result.artifacts {
            _ = try await retainTestArtifact(binding, runID: runID, store: store, projectRoot: root)
        }
        let intake = DefaultReleaseSignoffEvidenceAssembler(logicSynthesisLoader:
            NativeLogicSynthesisEngine(artifactStore: FileSystemLogicArtifactStore(rootDirectory: root)),
            logicSimulationLoader: NativeLogicSimulationEngine(artifactStore: FileSystemLogicArtifactStore(rootDirectory: root)))
        let intakeSource = ReleaseSignoffEvidenceSource(axis: .logicSynthesisEquivalence, producer: .logicSynthesisEquivalence,
            requestArtifact: synthesisRequest, resultArtifact: resultBinding, executionInputs: prerequisites,
            rawEvidence: result.artifacts.filter { $0.reference != resultBinding.reference },
            qualificationArtifact: synthesisRequest)
        let intakeData = try await store.loadArtifactContent(for: resultBinding)
        let intakeRequestData = try await store.loadArtifactContent(for: synthesisRequest)
        // Local intake proves checked replay only; it does not construct qualified release authority.
        let admitted = try await intake.evaluateActualCellSynthesis(intakeSource, data: intakeData,
            requestData: intakeRequestData, runID: runID,
            designDigest: synthesized.payload.netlist.reference.digest.hexadecimalValue, reading: store)
        #expect(admitted.evaluation.disposition == .passed)
        #expect(admitted.provenance == synthesized.provenance)
        #expect(admitted.checkedDesignOutput == synthesized.payload.netlist.reference)
        var missingClosure = intakeSource
        missingClosure.rawEvidence.removeAll { $0.reference == synthesized.payload.proof.reference }
        await #expect(throws: ReleaseSignoffEvidenceAssemblyError.self) {
            _ = try await intake.evaluateActualCellSynthesis(missingClosure, data: intakeData,
                requestData: intakeRequestData, runID: runID,
                designDigest: synthesized.payload.netlist.reference.digest.hexadecimalValue, reading: store)
        }
        let replay = LogicEquivalenceRequest(runID: runID, receipt: synthesized.receipt, limits: limits)
        let replayBinding = try writeJSON(replay, name: "replay.json", root: root, kind: .request)
        let replayExecutor = try XcircuiteFlowStageExecutorSpec.logicEquivalence(.init(requestPath: "replay.json")).makeExecutor(projectRoot: root)
        let checked = try await replayExecutor.execute(stage: .init(stageID: "logic.equivalence", displayName: "Replay"), context: context)
        #expect(checked.status == .succeeded, "\(checked.diagnostics)")
        _ = try await retainTestArtifact(replayBinding, runID: runID, store: store, projectRoot: root)
        var closure = [replayBinding.reference, synthesized.receipt.reference]
        for reference in request.inputs + synthesized.payload.artifacts.map(\.reference) where !closure.contains(reference) {
            closure.append(reference)
        }
        let closureBindings = try await XcircuiteRunArtifactBindingResolver().resolve(references: closure, runID: runID, infrastructure: store)
        let candidate = XcircuiteCandidateVerificationContext(runID: runID, stageID: "logic.equivalence",
            evidenceType: "actual-cell-proof", candidateRevision: .init(databaseID: try .init(high: 1, low: 1), revisionID: .init(high: 1, low: 2)),
            semanticGraphDigest: synthesized.receipt.reference.digest, commitReceipt: synthesized.receipt.reference,
            inputDeclarations: closure.map { .artifact($0) }, canonicalResultLogicalID: "logic-equivalence-result",
            attestationLogicalID: "checked-candidate", maximumArtifactByteCount: 1_048_576)
        let candidateBinding = try await store.persistProjectArtifact(content: JSONEncoder().encode(candidate),
            logicalID: XcircuiteCandidateVerificationContext.logicalID(for: "logic.equivalence"),
            relativePath: .init(segments: ["candidate-context.json"]),
            descriptor: .init(role: .input, kind: .evidence, format: .json), mode: .immutable)
        let candidateContext = context.withStageInputArtifacts([candidateBinding] + closureBindings)
            .withStageExecutionAttemptID(try .init(rawValue: "checked-candidate-attempt"))
        let candidateExecutor = XcircuiteCandidateAttestingFlowStageExecutor(wrapped: replayExecutor, producer: synthesized.payload.producer)
        let candidateReplay = try await candidateExecutor.execute(stage: .init(stageID: "logic.equivalence", displayName: "Candidate replay"), context: candidateContext)
        #expect(candidateReplay.status == .succeeded, "\(candidateReplay.diagnostics)")
        #expect(candidateReplay.artifacts.contains { $0.logicalID == "checked-candidate" })
        let retained = try await store.loadRunLedger(runID: runID)
        let consumption = try #require(retained.artifacts.first {
            $0.logicalID == (try XcircuiteCandidateVerificationContext.consumptionLogicalID(for: "logic.equivalence"))
        })
        let consumed = try JSONDecoder().decode(XcircuiteCandidateInputConsumption.self,
            from: await store.loadArtifactContent(for: consumption))
        #expect(consumed.inputArtifacts == closure)

        let simulationEvents = [LogicSimulationEventRecord(time: 1, updates: withTiming ? [.init(portIndex: 0, value: "1")]
            : [.init(portIndex: 0, value: "1"), .init(portIndex: 1, value: "0")])]
        var simulationInputs = prerequisites
        let simulationSpecification: LogicArtifactBinding?
        if profile == "inv" {
            let specification = LogicSimulationSpecification(designInputs: [synthesized.receipt.reference],
                events: simulationEvents, assertions: [.init(id: "mapped-inverter", observationIndex: 1,
                    time: 1, portIndex: 1, expectedValue: "0")])
            let binding = try writeJSON(specification, name: "simulation-specification.json", root: root, kind: .constraints)
            _ = try await retainTestArtifact(binding, runID: runID, store: store, projectRoot: root)
            simulationInputs.append(binding)
            simulationSpecification = try binding.logicArtifactBinding()
        } else { simulationSpecification = nil }
        let simulation = LogicEngineRuntime.LogicSimulationRequest(runID: runID, mappedReceipt: synthesized.receipt,
            specification: simulationSpecification, events: simulationEvents, limits: limits)
        _ = try writeJSON(simulation, name: "simulate.json", root: root, kind: .request)
        let simExecutor = try XcircuiteFlowStageExecutorSpec.logicSimulation(.init(requestInput: .path("simulate.json"),
            acceptancePolicy: profile == "inv" ? .requirePassed : .executionOnly)).makeExecutor(projectRoot: root)
        let simulated = try await simExecutor.execute(stage: .init(stageID: "logic.simulate", displayName: "Simulation"), context: context)
        #expect(simulated.status == .succeeded, "\(simulated.diagnostics)")
        let simulationResult = try #require(simulated.artifacts.first { $0.logicalID == "logic-simulation-result" })
        let simulationRequest = try StageArtifactReferenceBuilder().reference(for: root.appending(path: "simulate.json"),
            projectRoot: root, artifactID: "simulation-request", role: .input, kind: .request, format: .json)
        let simulationSource = ReleaseSignoffEvidenceSource(axis: .simulation, producer: .logicSimulation,
            requestArtifact: simulationRequest, resultArtifact: simulationResult,
            executionInputs: simulationInputs,
            rawEvidence: intakeSource.rawEvidence + simulated.artifacts.filter { $0.reference != simulationResult.reference },
            qualificationArtifact: simulationRequest)
        let simulationIntake = try await intake.evaluateCurrentSimulation(simulationSource,
            data: store.loadArtifactContent(for: simulationResult), requestData: store.loadArtifactContent(for: simulationRequest),
            runID: runID, designDigest: synthesized.payload.netlist.reference.digest.hexadecimalValue, reading: store)
        #expect(simulationIntake.evaluation.disposition == (profile == "inv" ? .passed : .blocked))
        if profile == "inv" {
            #expect(simulationIntake.provenance.inputs.contains(synthesized.payload.netlist.reference))
            #expect(simulationIntake.provenance.inputs.contains { $0.digest == constraints.timing?.pdkManifest.reference.digest })
            #expect(simulated.artifacts.contains { $0.logicalID.hasPrefix("logic-simulation-consumed-input-") && $0.producer == nil })
        } else { #expect(simulationIntake.evaluation.reason?.contains("acceptance contract") == true) }
        try Data("corrupt".utf8).write(to: synthesized.payload.proof.localFileURL(relativeTo: root, outputRoot: nil))
        let rejected = try await replayExecutor.execute(stage: .init(stageID: "logic.equivalence", displayName: "Corrupt replay"), context: context)
        #expect(rejected.status == .failed)
        await #expect(throws: (any Error).self) {
            _ = try await intake.evaluateActualCellSynthesis(intakeSource, data: intakeData,
                requestData: intakeRequestData, runID: runID,
                designDigest: synthesized.payload.netlist.reference.digest.hexadecimalValue, reading: store)
        }
        try Data("{\"schemaVersion\":3,\"runID\":\"actual-cell-flow\",\"inputs\":[]}".utf8).write(to: root.appending(path: "legacy.json"))
        let legacy = try XcircuiteFlowStageExecutorSpec.logicSynthesis(.init(requestPath: "legacy.json")).makeExecutor(projectRoot: root)
        let refused = try await legacy.execute(stage: .init(stageID: "logic.synthesize", displayName: "Legacy request"), context: context)
        #expect(refused.status == .failed && refused.artifacts.isEmpty)
        #expect(LogicToolDescriptors.simulation().capabilities.allSatisfy { !$0.outputFormats.contains(.vcd) })

    }

    private func runtimeLimits() -> LogicRuntimeLimits {
        .init(kernelMaximums: Dictionary(uniqueKeysWithValues: LogicResource.allCases.map { ($0.rawValue, UInt64(1_000_000_000)) }),
            maximumInputBytes: 50_000_000, maximumOutputBytes: 10_000_000, timeoutNanoseconds: 10_000_000_000,
            maximumTokens: 10_000, maximumTableEntries: 500, maximumNesting: 64, maximumCutInputs: 3,
            maximumCellInputs: 4, maximumCutsPerNode: 8, firstLibraryEntityID: 100_000, firstMappedEntityID: 1_000_000)
    }

    private func writeJSON<T: Encodable>(
        _ value: T,
        name: String,
        root: URL,
        kind: ArtifactKind
    ) throws -> FlowArtifactBinding {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        try data.write(to: root.appending(path: name), options: .atomic)
        return try StageArtifactReferenceBuilder().reference(
            for: root.appending(path: name),
            projectRoot: root,
            artifactID: name.replacingOccurrences(of: ".json", with: ""),
            role: .input,
            kind: kind,
            format: .json
        )
    }

    private func writeTextJSON(
        _ text: String,
        name: String,
        root: URL,
        kind: ArtifactKind
    ) throws -> FlowArtifactBinding {
        try Data(text.utf8).write(to: root.appending(path: name), options: .atomic)
        return try StageArtifactReferenceBuilder().reference(
            for: root.appending(path: name),
            projectRoot: root,
            artifactID: name.replacingOccurrences(of: ".json", with: ""),
            role: .input,
            kind: kind,
            format: .json
        )
    }

    private func makeContext(
        root: URL,
        runID: String,
        retaining artifacts: [FlowArtifactBinding] = []
    ) async throws -> FlowExecutionContext {
        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: root)
        try await workspaceStore.createWorkspace()
        _ = try await prepareTestRun(runID: runID, store: workspaceStore)
        for artifact in artifacts {
            _ = try await retainTestArtifact(
                artifact,
                runID: runID,
                store: workspaceStore,
                projectRoot: root
            )
        }
        let manifest = try await workspaceStore.loadManifest()
        return FlowExecutionContext(
            workspaceID: try FlowWorkspaceID(rawValue: manifest.identity.projectID),
            runID: runID,
            infrastructure: workspaceStore,
            toolRegistry: ToolRegistry(),
            healthResults: [:]
        )
    }

    private func makeRoot(name: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func removeRoot(_ root: URL) {
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record("Failed to remove temporary root: \(error)")
        }
    }
}
