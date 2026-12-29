import DesignFlowKernel
import Foundation
import STAEngine
import TimingCore
import Testing
import ToolQualification
@testable import Xcircuite

@Suite("Timing headless flow")
struct TimingHeadlessFlowTests {
    @Test("explicit STA byte ceiling refuses actual oversized inputs without escalation", .timeLimit(.minutes(1)))
    func explicitByteCeilingRefusesOversizedInput() async throws {
        let root = try makeProjectRoot(name: "sta-explicit-byte-ceiling")
        let digest = try writeSTAInputs(to: root)
        let context = try await makeContext(projectRoot: root, runID: "sta-explicit-byte-ceiling")
        let actualBytes = try Data(contentsOf: root.appending(path: "design.json")).count
        try #require(actualBytes > 1)
        let inputs = TimingSTAFlowInputs(design: .path("design.json"),
            libraries: [.init(input: .path("library.lib"), cornerIDs: ["typical"])],
            constraints: .path("constraints.sdc"), pdkManifest: .path("pdk.json"),
            topDesignName: "top", processID: "fixture-process", pdkVersion: "1", pdkDigest: digest,
            cornerIDs: ["typical"], maximumInputBytes: 1)
        let result = try await TimingSTAFlowStageExecutor(inputs: inputs).execute(
            stage: .init(stageID: "timing.sta", displayName: "STA byte ceiling"), context: context)
        #expect(result.status == .blocked && result.gates.first?.status == .blocked)
        #expect(result.diagnostics.first?.code == "TIMING_STA_INPUT_INVALID")
        #expect(result.diagnostics.first?.message.contains("requested ceiling 1") == true)
        #expect(result.artifacts.isEmpty)
        #expect(inputs.maximumInputBytes == 1)
    }

    @Test("host passes exact per-library corners to real native STA and retains distinct results", .timeLimit(.minutes(1)))
    func nativeSTAUsesExactLibraryCorners() async throws {
        let projectRoot = try makeProjectRoot(name: "timing-multi-corner")
        _ = try writeSTAInputs(to: projectRoot)
        let library = try String(contentsOf: projectRoot.appending(path: "library.lib"), encoding: .utf8)
        try library.replacingOccurrences(of: "values (\"1.0\")", with: "values (\"3.0\")")
            .write(to: projectRoot.appending(path: "slow.lib"), atomically: true, encoding: .utf8)
        let pdkDigest = try TimingSTAHostProcessFixture.writeManifest(
            to: projectRoot, libraries: ["typical": "library.lib", "slow": "slow.lib"]
        )
        let context = try await makeContext(projectRoot: projectRoot, runID: "sta-multi-corner")
        let designBinding = try StageArtifactReferenceBuilder().reference(
            for: projectRoot.appending(path: "design.json"), projectRoot: projectRoot,
            artifactID: "original-native-design", role: .input, kind: .netlist, format: .json
        )
        let typicalBinding = try StageArtifactReferenceBuilder().reference(
            for: projectRoot.appending(path: "library.lib"), projectRoot: projectRoot,
            artifactID: "original-typical-library", role: .input, kind: .timingLibrary, format: .liberty
        )
        let inputs = TimingSTAFlowInputs(
            design: .artifact(designBinding),
            libraries: [
                .init(input: .artifact(typicalBinding), cornerIDs: ["typical"]),
                .init(input: .path("slow.lib"), cornerIDs: ["slow"])
            ],
            constraints: .path("constraints.sdc"), pdkManifest: .path("pdk.json"),
            topDesignName: "top", processID: "fixture-process", pdkVersion: "1", pdkDigest: pdkDigest,
            modeIDs: ["functional"], cornerIDs: ["typical", "slow"], analysisKinds: [.setup]
        )
        let result = try await TimingSTAFlowStageExecutor(inputs: inputs).execute(
            stage: FlowStageDefinition(stageID: "timing.sta", displayName: "Timing STA"), context: context
        )
        #expect(result.status == .succeeded)
        #expect(result.gates.first?.status == .passed)
        let requestBinding = try #require(result.artifacts.first { $0.artifactID == "timing-sta-request" })
        let resultBinding = try #require(result.artifacts.first { $0.artifactID == "timing-sta-result" })
        #expect(await context.infrastructure.verifyArtifact(requestBinding).isVerified)
        #expect(await context.infrastructure.verifyArtifact(resultBinding).isVerified)
        let request = try JSONDecoder().decode(STARequest.self, from: await context.infrastructure.loadArtifactContent(for: requestBinding))
        let execution = try JSONDecoder().decode(STAExecutionResult.self, from: await context.infrastructure.loadArtifactContent(for: resultBinding))
        #expect(request.libraries.map(\.cornerIDs) == [["typical"], ["slow"]])
        #expect(request.requestedCornerIDs == ["typical", "slow"])
        #expect(request.design.reference == designBinding.reference)
        #expect(request.libraries[0].artifact.reference == typicalBinding.reference)
        #expect(execution.inputBindings == request.artifactBindings)
        let selection = try #require(execution.payload.processSelection)
        #expect(selection.manifest == request.pdkManifest.reference)
        #expect(selection.processID == "fixture-process")
        #expect(selection.pdkVersion == "1")
        #expect(selection.corners.map(\.cornerID) == ["typical", "slow"])
        #expect(execution.payload.analyzedCorners == ["typical", "slow"])
        #expect(selection.librariesByCorner["typical"] == request.libraries[0].artifact.reference)
        #expect(selection.librariesByCorner["slow"] == request.libraries[1].artifact.reference)
        #expect(abs(try #require(execution.payload.endpoints.first { $0.cornerID == "typical" }?.setupSlack) - 6e-9) < 1e-20)
        #expect(abs(try #require(execution.payload.endpoints.first { $0.cornerID == "slow" }?.setupSlack) - 4e-9) < 1e-20)
    }

    @Test("ambiguous or incomplete host mapping blocks before artifact resolution and publication", .timeLimit(.minutes(1)), arguments: ["ambiguous", "unmapped"])
    func invalidMappingBlocksBeforeDispatch(_ failure: String) async throws {
        let projectRoot = try makeProjectRoot(name: "timing-invalid-mapping")
        let context = try await makeContext(projectRoot: projectRoot, runID: "invalid-mapping")
        var inputs = TimingSTAFlowInputs(
            design: .path("missing.json"),
            libraries: [.init(input: .path("missing.lib"), cornerIDs: ["typical"])],
            constraints: .path("missing.sdc"), pdkManifest: .path("missing-pdk.json"),
            topDesignName: "top", processID: "fixture-process", pdkVersion: "1",
            pdkDigest: String(repeating: "0", count: 64), cornerIDs: ["typical"]
        )
        if failure == "ambiguous" { inputs.libraries.append(inputs.libraries[0]) }
        else { inputs.cornerIDs = ["slow"] }
        let result = try await TimingSTAFlowStageExecutor(inputs: inputs).execute(
            stage: FlowStageDefinition(stageID: "timing.sta", displayName: "Timing STA"), context: context
        )
        #expect(result.status == .blocked)
        #expect(result.gates.first?.status == .blocked)
        #expect(result.diagnostics.first?.code == "TIMING_STA_INPUT_INVALID")
        #expect(result.artifacts.isEmpty)
    }

    @Test("STA stage persists a digest-bound raw result", .timeLimit(.minutes(1)))
    func staStagePersistsResult() async throws {
        let projectRoot = try makeProjectRoot(name: "timing-sta-headless")
        let pdkDigest = try writeSTAInputs(to: projectRoot)
        let context = try await makeContext(projectRoot: projectRoot, runID: "sta-headless")
        let inputs = TimingSTAFlowInputs(
            design: .path("design.json"),
            libraries: [.init(input: .path("library.lib"), cornerIDs: ["typical"])],
            constraints: .path("constraints.sdc"),
            pdkManifest: .path("pdk.json"),
            topDesignName: "top",
            processID: "fixture-process",
            pdkVersion: "1",
            pdkDigest: pdkDigest,
            modeIDs: ["functional"],
            cornerIDs: ["typical"],
            analysisKinds: [.setup]
        )
        let result = try await TimingSTAFlowStageExecutor(inputs: inputs).execute(
            stage: FlowStageDefinition(stageID: "timing.sta", displayName: "Timing STA"),
            context: context
        )
        #expect(result.status == .succeeded)
        #expect(result.gates.first?.status == .passed)
        #expect(result.artifacts.contains { $0.artifactID == "timing-sta-result" })
        #expect(result.artifacts.first { $0.artifactID == "timing-sta-result" }.map { fileExists($0, projectRoot: projectRoot) } == true)
    }

    @Test("Timing STA artifact is reviewable and survives approval resume", .timeLimit(.minutes(1)))
    func staArtifactSurvivesReviewAndResume() async throws {
        let projectRoot = try makeProjectRoot(name: "timing-review-resume")
        let pdkDigest = try writeSTAInputs(to: projectRoot)
        let runID = "timing-review-resume"
        let inputs = TimingSTAFlowInputs(
            design: .path("design.json"),
            libraries: [.init(input: .path("library.lib"), cornerIDs: ["typical"])],
            constraints: .path("constraints.sdc"),
            pdkManifest: .path("pdk.json"),
            topDesignName: "top",
            processID: "fixture-process",
            pdkVersion: "1",
            pdkDigest: pdkDigest,
            modeIDs: ["functional"],
            cornerIDs: ["typical"],
            analysisKinds: [.setup]
        )
        let executor = TimingSTAFlowStageExecutor(inputs: inputs)

        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        try await workspaceStore.createWorkspace()
        let workspaceID = try await workspaceID(for: workspaceStore)
        let runtime = try XcircuiteFlowRuntime(
            toolRegistry: ToolRegistry(),
            healthResults: [:],
            executors: [executor],
            workspaceStore: workspaceStore
        )
        let blocked = try await runtime.run(
            request: FlowOperationRequest(
                workspaceID: workspaceID,
                runID: runID,
                intent: "Run timing STA with human review",
                stages: [
                    FlowStageDefinition(
                        stageID: "timing.sta",
                        displayName: "Timing STA",
                        requiresApproval: true
                    ),
                ]
            )
        )
        #expect(blocked.status == .blocked)

        let reviewBundler = DefaultFlowRunReviewBundler(
            loader: workspaceStore,
            persistence: workspaceStore
        )
        let bundle = try await reviewBundler.makeReviewBundle(
            runID: runID,
            workspaceID: workspaceID
        )
        let timingArtifact = try #require(bundle.artifacts.first {
            $0.stageID == "timing.sta"
                && $0.binding.path.hasSuffix("stages/timing.sta/raw/timing-sta-result.json")
        })
        #expect(timingArtifact.integrity?.status == .verified)
        #expect(!timingArtifact.reference.digest.hexadecimalValue.isEmpty)
        #expect(timingArtifact.reference.byteCount > 0)

        let inspector = DefaultFlowRunLedgerInspector(reviewBundler: reviewBundler)
        let approval = try await DefaultFlowGateApprovalRecorder(
            loader: workspaceStore,
            inspector: inspector,
            approvalPersistence: workspaceStore,
            artifactLocationValidator: DefaultFlowRunArtifactLocationValidator(storagePrefix: ".xcircuite")
        ).recordApproval(
            FlowGateApprovalRequest(
                workspaceID: workspaceID,
                runID: runID,
                stageID: "timing.sta",
                verdict: .approved,
                reviewer: "timing-reviewer",
                reviewerKind: .human
            )
        )
        #expect(approval.approval.stageID == "timing.sta")

        let resumed = try await runtime.resume(
            request: FlowRunResumeRequest(workspaceID: workspaceID, runID: runID)
        )
        #expect(resumed.result.status == .succeeded)
        #expect(resumed.summary.approvalCount == 1)
        #expect(resumed.summary.stages.contains { stage in
            stage.stageID == "timing.sta"
                && stage.artifactCount > 0
        })

        let resumedBundle = try await reviewBundler.makeReviewBundle(
            runID: runID,
            workspaceID: workspaceID
        )
        #expect(resumedBundle.artifacts.first(where: {
            $0.stageID == "timing.sta"
                && $0.binding.path.hasSuffix("stages/timing.sta/raw/timing-sta-result.json")
                && $0.integrity?.status == .verified
        }) != nil)
    }

    @Test("SI stage persists a reviewable result and fails its gate on violations", .timeLimit(.minutes(1)), arguments: [false, true])
    func signalIntegrityStagePersistsResult(unknownNets: Bool) async throws {
        let projectRoot = try makeProjectRoot(name: "timing-si-headless")
        let pdkDigest = try writeSTAInputs(to: projectRoot)
        let victim = unknownNets ? "victim" : "out"
        let aggressor = unknownNets ? "aggressor" : "in"
        try """
        *SPEF "IEEE 1481-1998"
        *CAP_UNIT 1 PF
        *RES_UNIT 1 OHM
        *D_NET \(victim) 0.03
        *CONN
        *P \(victim) O
        *CAP
        1 \(victim) 0.01
        2 \(victim) \(aggressor) 0.02
        *RES
        1 \(victim) \(aggressor) 100
        *END
        """.write(to: projectRoot.appending(path: "positive.spef"), atomically: true, encoding: .utf8)
        let context = try await makeContext(projectRoot: projectRoot, runID: "si-headless")
        let inputs = TimingSIFlowInputs(
            design: .path("design.json"),
            constraints: .path("constraints.sdc"),
            pdkManifest: .path("pdk.json"),
            parasitics: .path("positive.spef"),
            topDesignName: "top",
            processID: "fixture-process",
            pdkVersion: "1",
            pdkDigest: pdkDigest,
            modeIDs: ["functional"],
            maxDeltaDelay: 1e-12
        )
        let result = try await TimingSIFlowStageExecutor(inputs: inputs).execute(
            stage: FlowStageDefinition(stageID: "timing.signal-integrity", displayName: "Signal integrity"),
            context: context
        )
        let binding = try #require(result.artifacts.first { $0.artifactID == "timing-signal-integrity-result" })
        let store = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        let bytes = try await store.loadArtifactContent(for: binding)
        let retained = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let payload = try #require(retained["payload"] as? [String: Any])
        if unknownNets {
            #expect(result.status == .blocked)
            #expect(result.gates.first?.status == .blocked)
            #expect(result.diagnostics.contains { $0.code == "timing.signal_integrity.invalid_input" })
            #expect(retained["status"] as? String == "blocked")
            #expect(payload["parasiticReduction"] == nil)
            return
        }
        #expect(result.status == .succeeded)
        #expect(result.gates.first?.status == .failed)
        #expect(retained["status"] as? String == "completed")
        #expect(payload["violationCount"] as? Int == 1)
        let delay = try #require(payload["worstDeltaDelay"] as? Double)
        #expect(abs(delay - 1.38e-12) < 1e-25)
        let effective = try #require(payload["effectiveConfiguration"] as? [String: Any])
        let reduction = try #require(payload["parasiticReduction"] as? [String: Any])
        let policy = try #require(reduction["policyID"] as? String)
        #expect(policy == "equipotential-cap-load-v1")
        #expect(effective["reductionPolicyID"] as? String == policy)
    }

    private func makeProjectRoot(name: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func makeContext(projectRoot: URL, runID: String) async throws -> FlowExecutionContext {
        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        try await workspaceStore.createWorkspace()
        _ = try await prepareTestRun(runID: runID, store: workspaceStore)
        return FlowExecutionContext(
            workspaceID: try await workspaceID(for: workspaceStore),
            runID: runID,
            infrastructure: workspaceStore,
            toolRegistry: ToolRegistry(),
            healthResults: [:]
        )
    }

    private func workspaceID(
        for workspaceStore: XcircuiteWorkspaceStore
    ) async throws -> FlowWorkspaceID {
        let manifest = try await workspaceStore.loadManifest()
        return try FlowWorkspaceID(rawValue: manifest.identity.projectID)
    }

    private func writeSTAInputs(to projectRoot: URL) throws -> String {
        try """
        {"schemaVersion":1,"topDesignName":"top","ports":[{"name":"in","direction":"input"},{"name":"out","direction":"output"}],"instances":[{"name":"U1","cell":"INV","connections":{"A":"in","Y":"out"}}],"nets":[]}
        """.write(to: projectRoot.appending(path: "design.json"), atomically: true, encoding: .utf8)
        try """
        library (fixture) {
          time_unit : "1ns";
          capacitive_load_unit (1, pf);
          cell (INV) {
            pin (A) { direction : input; capacitance : 0.01; }
            pin (Y) {
              direction : output;
              timing () {
                related_pin : "A";
                timing_sense : negative_unate;
                cell_rise (t) { index_1 ("0.1"); index_2 ("0.0"); values ("1.0"); }
                cell_fall (t) { index_1 ("0.1"); index_2 ("0.0"); values ("1.0"); }
              }
            }
          }
        }
        """.write(to: projectRoot.appending(path: "library.lib"), atomically: true, encoding: .utf8)
        try """
        create_clock -name clk -period 10ns [get_ports in]
        set_input_delay 1ns -clock clk [get_ports in]
        set_output_delay 2ns -clock clk [get_ports out]
        """.write(to: projectRoot.appending(path: "constraints.sdc"), atomically: true, encoding: .utf8)
        return try TimingSTAHostProcessFixture.writeManifest(to: projectRoot, libraries: ["typical": "library.lib"])
    }

    private func fileExists(_ binding: FlowArtifactBinding, projectRoot: URL) -> Bool {
        guard case .local(_, _, let relativePath) = binding.availability else {
            return false
        }
        let url = projectRoot.appending(path: relativePath.stringValue)
        return FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }
}
import CircuiteFoundation
