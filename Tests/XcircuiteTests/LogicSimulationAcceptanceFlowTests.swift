import CircuiteFoundation
import DesignFlowKernel
import Foundation
import LogicEngineCore
import LogicEngineRuntime
import LogicKernelCore
import SignoffToolSupport
import Testing
import ToolQualification
@testable import Xcircuite

@Suite("Exact simulation specification flow acceptance")
struct LogicSimulationAcceptanceFlowTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LSI_SIMULATION_FLOW_CLI"] != nil),
          .timeLimit(.minutes(2)), arguments: ["passed", "failed", "unassessed", "stale", "tampered"])
    func builtCLISameRunAcceptance(profile: String) async throws {
        let environment = ProcessInfo.processInfo.environment
        let executable = URL(filePath: try #require(environment["LSI_SIMULATION_FLOW_CLI"]))
        let output = URL(filePath: try #require(environment["LSI_SIMULATION_FLOW_OUTPUT"]))
        let root = output.appending(path: "\(profile)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "same-run-\(profile)"
        _ = try await prepareTestRun(runID: runID, store: store)
        try Data("module top(input a,output y);assign y=a;endmodule".utf8).write(to: root.appending(path: "top.sv"))
        let source = try StageArtifactReferenceBuilder().reference(for: root.appending(path: "top.sv"), projectRoot: root,
            artifactID: "source", role: .input, kind: .rtl, format: .systemVerilog)
        _ = try await retainTestArtifact(source, runID: runID, store: store, projectRoot: root)
        let limits = LogicRuntimeLimits(kernelMaximums: Dictionary(uniqueKeysWithValues:
            LogicResource.allCases.map { ($0.rawValue, UInt64(1_000_000_000)) }),
            maximumInputBytes: 50_000_000, maximumOutputBytes: 10_000_000, timeoutNanoseconds: 10_000_000_000,
            maximumTokens: 10_000, maximumTableEntries: 500, maximumNesting: 64, maximumCutInputs: 3,
            maximumCellInputs: 4, maximumCutsPerNode: 8, firstLibraryEntityID: 100_000, firstMappedEntityID: 1_000_000)
        let events = [LogicSimulationEventRecord(time: 1, updates: [.init(portIndex: 0, value: "1")])]
        var specification: LogicArtifactBinding?
        if profile != "unassessed" {
            let spec = LogicSimulationSpecification(designInputs: [source.reference], logicalSourceNames: ["top.sv"],
                roots: ["top.sv"], top: "top", events: profile == "stale" ? [] : events,
                assertions: [.init(id: "output", observationIndex: 1, time: 1, portIndex: 1,
                    expectedValue: profile == "failed" ? "0" : "1")])
            let binding = try write(spec, name: "specification.json", root: root, kind: .constraints)
            _ = try await retainTestArtifact(binding, runID: runID, store: store, projectRoot: root)
            specification = try binding.logicArtifactBinding()
        }
        let request = try LogicEngineRuntime.LogicSimulationRequest(runID: runID,
            sources: [.init(logicalName: "top.sv", artifact: source.logicArtifactBinding())],
            roots: ["top.sv"], top: "top", specification: specification, events: events, limits: limits)
        _ = try write(request, name: "request.json", root: root, kind: .request)
        let spec = XcircuiteFlowRuntimeSpec(executors: [.logicSimulation(.init(requestInput: .path("request.json")))])
        try JSONEncoder().encode(spec).write(to: root.appending(path: "runtime.json"))
        let obstruction = root.appending(path: ".xcircuite/runs/\(runID)/stages/logic.simulate/raw")
        try FileManager.default.createDirectory(at: obstruction.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("output unavailable".utf8).write(to: obstruction)
        let workspaceID = try FlowWorkspaceID(rawValue: await store.loadManifest().identity.projectID)
        let initial = try await spec.makeRuntime(projectRoot: root).run(request: .init(workspaceID: workspaceID,
            runID: runID, intent: "Assess exact simulation specification", stages: [.init(stageID: "logic.simulate", displayName: "Simulation")],
            allowExistingRun: true))
        #expect(initial.status == .failed)
        let plan = try #require(try await store.loadRunLedger(runID: runID).plan)
        try FileManager.default.removeItem(at: obstruction)
        if profile == "tampered" {
            try Data("tampered".utf8).write(to: root.appending(path: "specification.json"))
        }
        let arguments = ["resume-run", "--project-root", root.path, "--run-id", runID,
            "--runtime-config", root.appending(path: "runtime.json").path]
        try JSONEncoder().encode(arguments).write(to: root.appending(path: "cli-arguments.json"))
        let process: TimedProcessResult
        do {
            process = try await TimedProcessRunner(timeoutSeconds: 45, maximumOutputByteCount: 4 * 1_024 * 1_024,
                cleanupTimeoutSeconds: 2).run(executableURL: executable, arguments: arguments, workingDirectory: root)
        } catch let error as TimedProcessError {
            if case .executionFailed(let failure) = error {
                try failure.standardOutputData.write(to: root.appending(path: "cli.stdout.json"))
                try failure.standardErrorData.write(to: root.appending(path: "cli.stderr.txt"))
                if let handle = failure.cleanupHandle { try await handle.close(timeoutSeconds: 2) }
            }
            throw error
        }
        try process.standardOutputData.write(to: root.appending(path: "cli.stdout.json"))
        try process.standardErrorData.write(to: root.appending(path: "cli.stderr.txt"))
        let ledger = try await store.loadRunLedger(runID: runID)
        #expect(ledger.runID == runID && ledger.plan == plan)
        if profile == "tampered" {
            #expect(process.exitCode != 0 || ledger.runManifest.status != .succeeded)
        } else {
            #expect(process.exitCode == 0, "\(process.standardError)")
            let resumed = try JSONDecoder().decode(FlowRunResumeResult.self, from: process.standardOutputData)
            #expect(resumed.result.runID == runID)
            #expect(resumed.result.status == (profile == "passed" ? .succeeded : profile == "unassessed" ? .blocked : .failed))
            let stage = try #require(resumed.result.stages.first)
            #expect(stage.gates.contains { $0.gateID == "logic.simulate.specification" && $0.status == .passed } == (profile == "passed"))
            #expect(ledger.stages.last?.status == stage.status)
        }
        Attachment.record(Array(try JSONEncoder().encode(ledger)), named: "\(profile)-same-run-ledger.json")
    }

    @Test(.timeLimit(.minutes(1)), arguments: ["passed", "failed", "unassessed", "execution", "failed-execution", "stale", "tampered"])
    func stageAndReleaseAcceptance(profile: String) async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "simulation-acceptance-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { do { try FileManager.default.removeItem(at: root) } catch { Issue.record(error) } }
        let sourceURL = root.appending(path: "top.sv")
        try Data("module top(input a,output y);assign y=a;endmodule".utf8).write(to: sourceURL)
        let source = try StageArtifactReferenceBuilder().reference(for: sourceURL, projectRoot: root,
            artifactID: "source", role: .input, kind: .rtl, format: .systemVerilog)
        let limits = LogicRuntimeLimits(kernelMaximums: Dictionary(uniqueKeysWithValues:
            LogicResource.allCases.map { ($0.rawValue, UInt64(1_000_000_000)) }),
            maximumInputBytes: 50_000_000, maximumOutputBytes: 10_000_000, timeoutNanoseconds: 10_000_000_000,
            maximumTokens: 10_000, maximumTableEntries: 500, maximumNesting: 64, maximumCutInputs: 3,
            maximumCellInputs: 4, maximumCutsPerNode: 8, firstLibraryEntityID: 100_000, firstMappedEntityID: 1_000_000)
        let events = [LogicSimulationEventRecord(time: 1, updates: [.init(portIndex: 0, value: "1")])]
        var inputs = [source]
        let specification: LogicArtifactBinding?
        if ["passed", "failed", "failed-execution", "tampered"].contains(profile) {
            let spec = LogicSimulationSpecification(designInputs: [source.reference], logicalSourceNames: ["top.sv"],
                roots: ["top.sv"], top: "top", events: events,
                assertions: [.init(id: "output", observationIndex: 1, time: 1, portIndex: 1,
                    expectedValue: profile.hasPrefix("failed") ? "0" : "1")])
            let binding = try write(spec, name: "specification.json", root: root, kind: .constraints)
            inputs.append(binding)
            specification = try binding.logicArtifactBinding()
        } else { specification = nil }
        let request = try LogicEngineRuntime.LogicSimulationRequest(runID: "same-run",
            sources: [.init(logicalName: "top.sv", artifact: source.logicArtifactBinding())],
            roots: ["top.sv"], top: "top", specification: specification, events: events, limits: limits)
        let requestBinding = try write(request, name: "request.json", root: root, kind: .request)
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        _ = try await prepareTestRun(runID: request.runID, store: store)
        for binding in inputs + [requestBinding] {
            _ = try await retainTestArtifact(binding, runID: request.runID, store: store, projectRoot: root)
        }
        let manifest = try await store.loadManifest()
        var context = FlowExecutionContext(workspaceID: try .init(rawValue: manifest.identity.projectID),
            runID: request.runID, infrastructure: store, toolRegistry: ToolRegistry(), healthResults: [:])
        if profile == "passed" {
            let closure = [requestBinding] + inputs
            let candidate = XcircuiteCandidateVerificationContext(runID: request.runID, stageID: "logic.simulate",
                evidenceType: "simulation-acceptance", candidateRevision: .init(databaseID: try .init(high: 1, low: 1),
                    revisionID: .init(high: 1, low: 2)), semanticGraphDigest: source.digest,
                commitReceipt: requestBinding.reference, inputDeclarations: closure.map { .artifact($0.reference) },
                canonicalResultLogicalID: "logic-simulation-result", attestationLogicalID: "simulation-candidate",
                maximumArtifactByteCount: 1_048_576)
            let candidateBinding = try await store.persistProjectArtifact(content: JSONEncoder().encode(candidate),
                logicalID: XcircuiteCandidateVerificationContext.logicalID(for: "logic.simulate"),
                relativePath: .init(segments: ["candidate-context.json"]),
                descriptor: .init(role: .input, kind: .evidence, format: .json), mode: .immutable)
            context = context.withStageInputArtifacts([candidateBinding] + closure)
                .withStageExecutionAttemptID(try .init(rawValue: "simulation-attempt"))
        }
        let policy: LogicSimulationAcceptancePolicy = profile.contains("execution") ? .executionOnly : .requirePassed
        let engine: (any LogicSimulationExecuting)? = ["stale", "tampered"].contains(profile)
            ? AlteredSimulationEngine(root: root, profile: profile) : nil
        let stage = try await LogicSimulationFlowStageExecutor(requestInput: .artifact(requestBinding), engine: engine,
            acceptancePolicy: policy).execute(stage: .init(stageID: "logic.simulate", displayName: "Simulation"), context: context)
        try DefaultFlowStageResultValidator().validate(stage, expectedStageID: "logic.simulate")
        if ["stale", "tampered"].contains(profile) {
            #expect(stage.status == .failed && !stage.gates.contains { $0.gateID.hasSuffix(".specification") && $0.status == .passed })
            #expect(stage.diagnostics.contains { $0.code == "LOGIC_SIMULATION_ADAPTER_ERROR" })
            return
        }
        #expect(stage.status == (profile.hasPrefix("failed") ? .failed : profile == "unassessed" ? .blocked : .succeeded))
        #expect(stage.gates.contains { $0.gateID == "logic.simulate.execution" && $0.status == .passed })
        #expect(stage.gates.contains { $0.gateID == "logic.simulate.specification" && $0.status == .passed } == (profile == "passed"))
        if profile == "execution" { #expect(!stage.gates.contains { $0.gateID.hasSuffix(".specification") }) }
        if profile.hasPrefix("failed") { #expect(stage.diagnostics.contains { $0.code == "LOGIC_SIMULATION_ASSERTION_FAILED" && $0.message.contains("output") }) }
        let resultBinding = try #require(stage.artifacts.first { $0.logicalID == "logic-simulation-result" })
        let resultData = try await store.loadArtifactContent(for: resultBinding)
        let result = try JSONDecoder().decode(LogicEngineRuntime.LogicSimulationResult.self, from: resultData)
        if profile == "passed" {
            let ledger = try await store.loadRunLedger(runID: request.runID)
            let binding = try #require(ledger.artifacts.first {
                $0.logicalID == (try XcircuiteCandidateVerificationContext.consumptionLogicalID(for: "logic.simulate"))
            })
            let consumed = try JSONDecoder().decode(XcircuiteCandidateInputConsumption.self,
                from: await store.loadArtifactContent(for: binding))
            #expect(consumed.inputArtifacts == [requestBinding.reference] + request.inputs)
        }
        #expect(result.status == .completed)
        #expect(result.provenance.inputs == (try canonicalBindings(inputs)).map(\.reference))
        #expect(result.artifactBindings.count == 3 && result.artifactBindings.contains(result.acceptance))
        for binding in stage.artifacts {
            _ = try await retainTestArtifact(binding, runID: request.runID, store: store, projectRoot: root)
        }
        let sourceEvidence = ReleaseSignoffEvidenceSource(axis: .simulation, producer: .logicSimulation,
            requestArtifact: requestBinding, resultArtifact: resultBinding, executionInputs: inputs,
            rawEvidence: stage.artifacts.filter { $0.reference != resultBinding.reference }, qualificationArtifact: requestBinding)
        let assembler = DefaultReleaseSignoffEvidenceAssembler(logicSimulationLoader:
            NativeLogicSimulationEngine(artifactStore: FileSystemLogicArtifactStore(rootDirectory: root)))
        let admitted = try await assembler.evaluateCurrentSimulation(sourceEvidence, data: resultData,
            requestData: store.loadArtifactContent(for: requestBinding), runID: request.runID,
            designDigest: source.digest.hexadecimalValue, reading: store)
        #expect(admitted.evaluation.disposition == (profile.hasPrefix("failed") ? .failed : profile == "passed" ? .passed : .blocked))
        #expect(admitted.checkedDesignOutput == source.reference)
        await #expect(throws: (any Error).self) {
            _ = try await assembler.evaluateCurrentSimulation(sourceEvidence, data: resultData,
                requestData: store.loadArtifactContent(for: requestBinding), runID: "foreign-run",
                designDigest: source.digest.hexadecimalValue, reading: store)
        }
        await #expect(throws: (any Error).self) {
            _ = try await assembler.evaluateCurrentSimulation(sourceEvidence, data: resultData,
                requestData: store.loadArtifactContent(for: requestBinding), runID: request.runID,
                designDigest: String(repeating: "0", count: 64), reading: store)
        }
        var incomplete = sourceEvidence
        incomplete.rawEvidence.removeAll { $0.reference == result.acceptance.reference }
        await #expect(throws: (any Error).self) {
            _ = try await assembler.evaluateCurrentSimulation(incomplete, data: resultData,
                requestData: store.loadArtifactContent(for: requestBinding), runID: request.runID,
                designDigest: source.digest.hexadecimalValue, reading: store)
        }
        try Data("tampered".utf8).write(to: result.acceptance.localFileURL(relativeTo: root, outputRoot: nil))
        await #expect(throws: (any Error).self) {
            _ = try await assembler.evaluateCurrentSimulation(sourceEvidence, data: resultData,
                requestData: store.loadArtifactContent(for: requestBinding), runID: request.runID,
                designDigest: source.digest.hexadecimalValue, reading: store)
        }
    }

    @Test func serializedPolicyDefaultsToAssessedAcceptance() throws {
        let spec = XcircuiteFlowStageExecutorSpec.LogicSimulation(requestInput: .path("request.json"))
        let bytes = try JSONEncoder().encode(spec)
        var object = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        object.removeValue(forKey: "acceptancePolicy")
        let decoded = try JSONDecoder().decode(XcircuiteFlowStageExecutorSpec.LogicSimulation.self,
            from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded.acceptancePolicy == .requirePassed)
        let explicit = XcircuiteFlowStageExecutorSpec.LogicSimulation(requestInput: .path("request.json"), acceptancePolicy: .executionOnly)
        #expect(try JSONDecoder().decode(XcircuiteFlowStageExecutorSpec.LogicSimulation.self,
            from: JSONEncoder().encode(explicit)).acceptancePolicy == .executionOnly)
    }

    @Test(.timeLimit(.minutes(1)))
    func checkedAvailabilityPreservesRetainedAuthority() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "simulation-availability-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { do { try FileManager.default.removeItem(at: root) } catch { Issue.record(error) } }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        _ = try await prepareTestRun(runID: "availability", store: store)
        let original = try write(["original": true], name: "original.json", root: root, kind: .netlist)
        let producer = try ProducerIdentity(kind: .engine, identifier: "original-synthesis", version: "1")
        let retained = try FlowArtifactBinding(logicalID: original.logicalID, reference: original.reference,
            availability: original.availability, producer: producer)
        _ = try await retainTestArtifact(retained, runID: "availability", store: store, projectRoot: root)
        let alternate = try FlowArtifactBinding(logicalID: "consumed-original", reference: retained.reference,
            availability: retained.availability, producer: nil)
        let hidden = try write(["internal": true], name: "internal.json", root: root, kind: .netlist)
        let outputRelative = try LogicArtifactBinding(reference: hidden.reference,
            availability: .local(artifactID: hidden.reference.id,
                rootID: .init(rawValue: LogicArtifactBinding.outputRootIdentifier), relativePath: hidden.requireLocalRelativePath()))
        let localized = try outputRelative.flowConsumedArtifactBinding(logicalID: hidden.logicalID, projectRoot: root, outputRoot: root)
        #expect(localized == hidden)
        let resolver = XcircuiteRunArtifactBindingResolver()
        let resolved = try await resolver.resolve(references: [retained.reference, hidden.reference],
            runID: "availability", infrastructure: store, additionalAvailableArtifacts: [alternate, hidden])
        #expect(resolved == [retained, hidden])
        #expect(resolved[0].producer == producer && resolved[1].producer == nil)

        let foreign = try FlowArtifactBinding(logicalID: "foreign-internal", reference: hidden.reference,
            availability: .local(artifactID: hidden.reference.id, rootID: .init(rawValue: "foreign-root"),
                relativePath: hidden.requireLocalRelativePath()))
        await #expect(throws: XcircuiteRunArtifactBindingResolutionError.self) {
            _ = try await resolver.resolve(references: [hidden.reference], runID: "availability", infrastructure: store,
                additionalAvailableArtifacts: [foreign])
        }
        #expect(throws: (any Error).self) {
            _ = try outputRelative.flowConsumedArtifactBinding(logicalID: "outside-project", projectRoot: root,
                outputRoot: root.deletingLastPathComponent())
        }
        let bytes = try Data(contentsOf: root.appending(path: "original.json"))
        try bytes.write(to: root.appending(path: "original-copy.json"))
        let copy = try StageArtifactReferenceBuilder().reference(for: root.appending(path: "original-copy.json"),
            projectRoot: root, artifactID: "original-copy", role: retained.role, kind: retained.kind, format: retained.format)
        #expect(copy.reference == retained.reference)
        try Data("changed original".utf8).write(to: root.appending(path: "original.json"))
        await #expect(throws: XcircuiteRunArtifactBindingResolutionError.self) {
            _ = try await resolver.resolve(references: [retained.reference], runID: "availability", infrastructure: store,
                additionalAvailableArtifacts: [copy])
        }
        try bytes.write(to: root.appending(path: "original.json"))
        _ = try await retainTestArtifact(copy, runID: "availability", store: store, projectRoot: root)
        await #expect(throws: XcircuiteRunArtifactBindingResolutionError.self) {
            _ = try await resolver.resolve(references: [retained.reference], runID: "availability", infrastructure: store,
                additionalAvailableArtifacts: [alternate])
        }
    }

    private func write<Value: Encodable>(_ value: Value, name: String, root: URL, kind: ArtifactKind) throws -> FlowArtifactBinding {
        try JSONEncoder().encode(value).write(to: root.appending(path: name))
        return try StageArtifactReferenceBuilder().reference(for: root.appending(path: name), projectRoot: root,
            artifactID: name, role: .input, kind: kind, format: .json)
    }

    private func canonicalBindings(_ bindings: [FlowArtifactBinding]) throws -> [FlowArtifactBinding] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try bindings.sorted { try encoder.encode($0.reference).lexicographicallyPrecedes(encoder.encode($1.reference)) }
    }
}

private struct AlteredSimulationEngine: LogicSimulationExecuting {
    let root: URL
    let profile: String
    func execute(_ request: LogicEngineRuntime.LogicSimulationRequest) async throws -> LogicEngineRuntime.LogicSimulationResult {
        let actual = profile == "stale" ? LogicEngineRuntime.LogicSimulationRequest(runID: request.runID,
            sources: request.sources, roots: request.roots, top: request.top, mappedReceipt: request.mappedReceipt,
            specification: request.specification, events: [.init(time: 2, updates: [.init(portIndex: 0, value: "0")])],
            limits: request.limits, artifactDirectory: request.artifactDirectory) : request
        let result = try await NativeLogicSimulationEngine(artifactStore: FileSystemLogicArtifactStore(rootDirectory: root)).execute(actual)
        if profile == "tampered" {
            try Data("tampered".utf8).write(to: result.acceptance.localFileURL(relativeTo: root, outputRoot: nil))
        }
        return result
    }
}
