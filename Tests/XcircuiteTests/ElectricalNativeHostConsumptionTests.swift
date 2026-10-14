import CircuiteFoundation
import DesignFlowKernel
import ElectricalSignoffCore
import ElectricalSignoffEngine
import Foundation
import SignoffToolSupport
import Testing
import Xcircuite

@Suite(.serialized, .timeLimit(.minutes(3)))
struct ElectricalNativeHostConsumptionTests {
    @Test func nativePowerIntegrityThroughAPIAndBuiltCLI() async throws {
        let environment = ProcessInfo.processInfo.environment
        let fixtures = URL(filePath: try #require(environment["LSI_ELECTRICAL_HOST_FIXTURES"]))
        let output = URL(filePath: try #require(environment["LSI_ELECTRICAL_HOST_OUTPUT_ROOT"]))
            .appending(path: "native-host-\(UUID())")
        let executable = URL(filePath: try #require(environment["LSI_ELECTRICAL_HOST_CLI"]))
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for scenario in ["source-width-1000", "source-width-2000", "unknown-corner", "numeric-overflow"] {
            for mode in ["api", "cli"] {
                let root = output.appending(path: scenario).appending(path: mode)
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                let store = try XcircuiteWorkspaceStore(projectRoot: root)
                let source = fixtures.appending(path: scenario)
                let requestName = scenario.hasPrefix("source-width") ? "analysis-request.json" : "request.json"
                let original = try JSONDecoder().decode(ElectricalSignoffRequest.self,
                    from: Data(contentsOf: source.appending(path: requestName)))
                var request = original
                request.runID = "host-\(scenario)-\(mode)"
                request.inputBindings = try original.inputBindings.map { binding in
                    guard case .local(let artifactID, _, let path) = binding.availability else {
                        throw ElectricalArtifactBindingError.availabilityIdentityMismatch
                    }
                    let destination = root.appending(path: path.stringValue)
                    try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                        withIntermediateDirectories: true)
                    let bytes = try Data(contentsOf: source.appending(path: path.stringValue))
                    try bytes.write(to: destination)
                    #expect(try Data(contentsOf: destination) == bytes)
                    return try ElectricalArtifactBinding(logicalID: binding.logicalID, reference: binding.reference,
                        availability: .local(artifactID: artifactID,
                            rootID: store.artifactRootID, relativePath: path))
                }
                #expect(request.inputs == original.inputs)
                #expect(request.configuration == original.configuration)
                try request.validate()
                let runtimeSpec = XcircuiteFlowRuntimeSpec(executors: [.electricalSignoff(.init(
                    stageID: "electrical", requestPath: "host-request.json", axes: [.powerIntegrity]))])
                let runSpec = XcircuiteFlowRunSpec(runID: request.runID,
                    intent: "Consume retained native electrical fixtures through the Host",
                    stages: [.init(stageID: "electrical", displayName: "Native power integrity")])
                let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(request).write(to: root.appending(path: "host-request.json"))
                try encoder.encode(runtimeSpec).write(to: root.appending(path: "runtime.json"))
                try encoder.encode(runSpec).write(to: root.appending(path: "run.json"))
                let flow: FlowRunResult
                if mode == "api" {
                    try await store.createWorkspace()
                    let workspaceID = try FlowWorkspaceID(rawValue: await store.loadManifest().identity.projectID)
                    let runtime = try await runtimeSpec.makeRuntime(projectRoot: root)
                    flow = try await runtime.run(request: runSpec.makeRequest(workspaceID: workspaceID))
                    try encoder.encode(flow).write(to: root.appending(path: "api-result.json"))
                } else {
                    let arguments = ["run", "--project-root", root.path, "--run-spec",
                        root.appending(path: "run.json").path, "--runtime-config",
                        root.appending(path: "runtime.json").path]
                    try encoder.encode(arguments).write(to: root.appending(path: "cli-arguments.json"))
                    let result: TimedProcessResult
                    do {
                        result = try await TimedProcessRunner(timeoutSeconds: 30,
                            maximumOutputByteCount: 4 * 1_024 * 1_024, cleanupTimeoutSeconds: 2)
                            .run(executableURL: executable, arguments: arguments, workingDirectory: root)
                    } catch let error as TimedProcessError {
                        if case .executionFailed(let failure) = error {
                            try failure.standardOutputData.write(to: root.appending(path: "cli.stdout.bin"))
                            try failure.standardErrorData.write(to: root.appending(path: "cli.stderr.bin"))
                            if let handle = failure.cleanupHandle { try await handle.close(timeoutSeconds: 2) }
                        }
                        throw error
                    }
                    try result.standardOutputData.write(to: root.appending(path: "cli.stdout.bin"))
                    try result.standardErrorData.write(to: root.appending(path: "cli.stderr.bin"))
                    #expect(result.exitCode == 0, "\(result.standardError)")
                    flow = try JSONDecoder().decode(FlowRunResult.self, from: result.standardOutputData)
                }
                try await assertRetainedTruth(flow: flow, request: request, scenario: scenario, root: root)
                Attachment.record(Array(try encoder.encode(flow)), named: "\(scenario)-\(mode)-flow.json")
            }
        }
    }

    private func assertRetainedTruth(flow: FlowRunResult, request: ElectricalSignoffRequest,
        scenario: String, root: URL) async throws {
        let reopened = try XcircuiteWorkspaceStore(projectRoot: root)
        let ledger = try await reopened.loadAttestedRunLedger(runID: request.runID)
        #expect(ledger.runManifest.status == flow.status && ledger.runID == request.runID)
        let stage = try #require(flow.stages.first)
        #expect(ledger.stages.first?.artifacts == stage.artifacts)
        for binding in stage.artifacts { #expect((await reopened.verifyArtifact(binding)).isVerified) }
        let requestBinding = try #require(stage.artifacts.first { $0.logicalID == "electrical-signoff-request" })
        let retainedRequest = try JSONDecoder().decode(ElectricalSignoffRequest.self,
            from: await reopened.loadArtifactContent(for: requestBinding))
        #expect(retainedRequest == request)
        let binding = try #require(stage.artifacts.first { $0.logicalID == "electrical-signoff-run-result" })
        let result = try JSONDecoder().decode(ElectricalSignoffRunResult.self,
            from: await reopened.loadArtifactContent(for: binding))
        try result.validate()
        let axis = try #require(result.axisResults[.powerIntegrity])
        #expect(axis.provenance.inputs == request.executionInputArtifacts)
        #expect(axis.provenance.invocation?.mode == .inProcess)
        if scenario.hasPrefix("source-width") {
            #expect(result.status == .completed && axis.status == .completed)
            let width = scenario == "source-width-1000" ? 1.0 : 2.0
            // Retained fixture law: 0.002 ohms/square, length 10 um, thickness 0.2 um,
            // static current 0.01 A and dynamic current 0.03 A.
            let resistance = 0.002 * 10 / width
            let voltageBudget = 16 * Double.ulpOfOne * 1.8
            let densityBudget = voltageBudget / resistance / (width * 0.2)
            let metrics = Dictionary(uniqueKeysWithValues: axis.payload.metrics.map { ($0.name, $0.value) })
            #expect(abs(try #require(metrics["static-ir-drop"]) - 0.01 * resistance) <= voltageBudget)
            #expect(abs(try #require(metrics["dynamic-ir-drop"]) - 0.03 * resistance) <= voltageBudget)
            #expect(abs(try #require(metrics["segment-current-density"]) - 0.03 / (width * 0.2)) <= densityBudget)
            #expect(flow.status == (width == 1 ? .failed : .succeeded))
            #expect(stage.gates.first { $0.gateID == "electromigration" }?.status == (width == 1 ? .failed : .passed))
            #expect(stage.gates.first { $0.gateID == "ir-drop" }?.status == (width == 1 ? .failed : .passed))
            #expect(!axis.artifactBindings.isEmpty)
            for artifact in axis.artifactBindings {
                let matching = try #require(stage.artifacts.first { $0.reference == artifact.reference })
                #expect(!(try await reopened.loadArtifactContent(for: matching)).isEmpty)
            }
        } else {
            #expect(axis.payload.metrics.isEmpty)
            if scenario == "unknown-corner" {
                #expect(result.status == .blocked && axis.status == .blocked && flow.status == .blocked)
                #expect(axis.diagnostics.contains { $0.code.rawValue == "electrical.topology.insufficient-semantics" })
            } else {
                #expect(result.status == .failed && axis.status == .failed && flow.status == .failed)
                #expect(axis.diagnostics.contains { $0.code.rawValue == "electrical.numeric.invalid" })
            }
        }
    }
}
