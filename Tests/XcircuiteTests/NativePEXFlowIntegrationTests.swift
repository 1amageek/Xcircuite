import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation
import PEXEngine
import Testing
import ToolQualification
@testable import Xcircuite

@Suite("Native PEX host composition")
struct NativePEXFlowIntegrationTests {
    @Test("Direct Core input executes native PEX and survives approval resume", .timeLimit(.minutes(1)), arguments: [false, true])
    func directNativeInputAndApprovalResume(sharedProfile: Bool) async throws {
        let root = try makeRoot()
        defer { remove(root) }
        let fixture = try NativePEXFlowFixture(root: root, sharedProfile: sharedProfile)
        let store = try await makeStore(root)
        let workspaceID = try await workspaceID(store)
        let runtime = try XcircuiteFlowRuntime(toolRegistry: ToolRegistry(), healthResults: [:], executors: [
            PEXFlowStageExecutor(stageID: "pex", toolID: "pex-native", request: fixture.request,
                                 engine: DefaultPEXEngine.withDefaults()),
        ], workspaceStore: store)
        let blocked = try await runtime.run(request: FlowOperationRequest(
            workspaceID: workspaceID, runID: "native-review", intent: "Extract and review native parasitics",
            stages: [FlowStageDefinition(stageID: "pex", displayName: "Native PEX", requiresApproval: true)]
        ))
        #expect(blocked.status == .blocked, "\(blocked)")
        let stage = try #require(blocked.stages.first)
        let result = try loadPEXResult(stage, root: root)
        try assertNative(result)
        if sharedProfile {
            let roles = result.artifactManifest.artifacts.filter { $0.processProfileInputRole != nil }
            #expect(roles.count == 4)
            #expect(Set(roles.compactMap(\.processProfileInputRole)) == Set([
                .primaryDeck, .cornerDeck("tt"), .requiredView("technologyLEF"),
                .requiredView(PEXProcessProfileReference.qualificationProfileViewRole)]))
            #expect(Set(roles.map(\.relativePath)).count == 1)
            #expect(Set(roles.compactMap { $0.reference?.id }).count == 1)
            for role in roles {
                let reference = try #require(role.reference)
                #expect(stage.artifacts.contains { $0.logicalID == role.id.rawValue && $0.reference == reference && $0.producer == role.producer })
                let bytes = try await store.verifiedData(for: reference)
                #expect(UInt64(bytes.count) == reference.id.byteCount)
            }
        }
        #expect(stage.gates.contains { $0.gateID == "artifact-integrity" && $0.status == .passed })
        #expect(stage.artifacts.contains { $0.artifactID == "pex-native-configuration-input" })
        #expect(stage.artifacts.contains { $0.artifactID == fixture.request.nativeInput?.calibrations.first?.recordID })
        let calibration = try #require(fixture.request.nativeInput?.calibrations.first)
        let hostCalibration = try #require(stage.artifacts.first { $0.artifactID == "pex-native-\(calibration.recordID)" })
        #expect(hostCalibration.reference.id == calibration.artifactID)
        #expect(Set(stage.artifacts.map(\.artifactID)).count == stage.artifacts.count)
        let retainedRequest = try loadRequest(stage, root: root)
        let captured = try #require(retainedRequest.nativeInput)
        #expect(captured.configurationURL != fixture.request.nativeInput?.configurationURL)
        #expect(captured.calibrations.map(\.artifactID) == fixture.request.nativeInput?.calibrations.map(\.artifactID))
        #expect(retainedRequest.executionInputArtifacts.contains { $0.id == stage.artifacts.first(where: {
            $0.artifactID == "pex-native-configuration-input"
        })?.reference.id })
        let bundler = DefaultFlowRunReviewBundler(loader: store, persistence: store)
        let inspector = DefaultFlowRunLedgerInspector(reviewBundler: bundler)
        let bundle = try await bundler.makeReviewBundle(runID: "native-review", workspaceID: workspaceID)
        #expect(bundle.artifacts.contains { $0.binding.logicalID == "pex-native-configuration-input" && $0.integrity?.status == .verified })
        for role in result.artifactManifest.artifacts where role.processProfileInputRole != nil {
            #expect(bundle.artifacts.contains { $0.binding.logicalID == role.id.rawValue && $0.binding.reference == role.reference && $0.integrity?.status == .verified })
        }
        try removeOriginals(fixture)
        _ = try await DefaultFlowGateApprovalRecorder(loader: store, inspector: inspector, approvalPersistence: store,
            artifactLocationValidator: DefaultFlowRunArtifactLocationValidator(storagePrefix: ".xcircuite")
        ).recordApproval(FlowGateApprovalRequest(workspaceID: workspaceID, runID: "native-review", stageID: "pex",
                                                verdict: .approved, reviewer: "native-reviewer", reviewerKind: .human))
        let resumed = try await runtime.resume(request: FlowRunResumeRequest(workspaceID: workspaceID, runID: "native-review"))
        #expect(resumed.result.status == .succeeded)
        #expect(resumed.summary.approvalCount == 1)
        #expect(resumed.result.stages.first?.artifacts == stage.artifacts)
        let ledger = try await store.loadRunLedger(runID: "native-review")
        #expect(ledger.stages.first?.artifacts == stage.artifacts)
    }

    @Test("Runtime spec consumes exact producer artifacts and file technology", .timeLimit(.minutes(1)))
    func generatedInputsThroughRuntimeSpec() async throws {
        let root = try makeRoot()
        defer { remove(root) }
        let fixture = try NativePEXFlowFixture(root: root)
        let store = try await makeStore(root)
        let native = try await nativeSpec(fixture, store: store)
        try JSONEncoder().encode(fixture.technology).write(to: root.appending(path: "technology.json"))
        let technology = try await store.makeArtifactBinding(forProjectRelativePath: "technology.json", logicalID: "technology",
                                                             role: .output, kind: .technology, format: .json)
        let layout = try await store.makeArtifactBinding(forProjectRelativePath: "input.gds", logicalID: "layout",
                                                        role: .output, kind: .layout, format: .gdsii)
        let netlist = try await store.makeArtifactBinding(forProjectRelativePath: "source.spice", logicalID: "source",
                                                         role: .output, kind: .netlist, format: .spice)
        guard case .artifact(let document) = native.referenceInput,
              case .artifact(let configuration) = native.configurationInput else {
            Issue.record("Expected exact native bindings"); return
        }
        func selected(_ binding: FlowArtifactBinding) -> XcircuiteFlowInputReference {
            .stageArtifact(.init(stageID: "generate", artifactID: binding.artifactID,
                                 kind: binding.kind, format: binding.format))
        }
        let pex = XcircuiteFlowStageExecutorSpec.PEX(stageID: "pex", layoutInput: selected(layout), layoutFormat: .gds,
            sourceNetlistInput: selected(netlist), topCell: "TOP", corners: [.init(id: "tt")],
            technology: .input(selected(technology)), technologyByCorner: ["tt": .input(selected(technology))],
            nativeInput: .init(referenceInput: selected(document), configurationInput: selected(configuration)),
            backendSelection: .init(backendID: "native"))
        let decoded = try JSONDecoder().decode(XcircuiteFlowRuntimeSpec.self,
            from: JSONEncoder().encode(XcircuiteFlowRuntimeSpec(executors: [.pex(pex)])))
        try decoded.validate()
        guard case .pex(let decodedPEX) = try #require(decoded.executors.first) else {
            Issue.record("Expected PEX spec"); return
        }
        #expect(decodedPEX.nativeInput == pex.nativeInput)
        let executor = try decoded.executors[0].makeExecutor(projectRoot: root)
        let runtime = try XcircuiteFlowRuntime(toolRegistry: ToolRegistry(), healthResults: [:], executors: [
            NativeInputProducer(artifacts: [document, configuration, layout, netlist, technology]), executor,
        ], workspaceStore: store)
        let result = try await runtime.run(request: FlowOperationRequest(workspaceID: try await workspaceID(store),
            runID: "generated-native", intent: "Consume generated exact native inputs", stages: [
                .init(stageID: "generate", displayName: "Generate inputs"),
                .init(stageID: "pex", displayName: "Extract"),
            ]))
        #expect(result.status == .succeeded, "\(result)")
        let stage = try #require(result.stages.first { $0.stageID == "pex" })
        try assertNative(loadPEXResult(stage, root: root))
        let request = try loadRequest(stage, root: root)
        #expect(request.corners.map(\.id.value) == ["tt"])
        #expect(request.technologyByCorner.keys.sorted() == ["tt"])
        #expect(stage.artifacts.contains { $0.artifactID == "pex-native-reference-input" })
        #expect(stage.artifacts.contains { $0.artifactID == "pex-technology-input" })
        #expect(stage.artifacts.contains { $0.artifactID == "pex-technology-corner-0-input" })
        #expect(Set(request.executionInputArtifacts.map(\.id)).count == request.executionInputArtifacts.count)
    }

    @Test("Native candidate consumes exact original descriptors and reused technology once", .timeLimit(.minutes(1)),
          arguments: [false, true])
    func candidateOriginalInputIdentity(_ wrongDescriptor: Bool) async throws {
        let root = try makeRoot()
        defer { remove(root) }
        let fixture = try NativePEXFlowFixture(root: root)
        let store = try await makeStore(root)
        let native = try await nativeSpec(fixture, store: store)
        guard case .artifact(let document) = native.referenceInput,
              case .artifact(let configuration) = native.configurationInput else {
            Issue.record("Expected exact native bindings"); return
        }
        let layout = try await store.makeArtifactBinding(forProjectRelativePath: "input.gds", logicalID: "layout",
            role: .output, kind: .layout, format: .gdsii)
        let source = try await store.makeArtifactBinding(forProjectRelativePath: "source.spice", logicalID: "source",
            role: .output, kind: .netlist, format: .spice)
        let calibration = try await store.makeArtifactBinding(forProjectRelativePath: "calibration.bin", logicalID: "calibration",
            role: .input, kind: ArtifactKind(rawValue: PEXArtifactKind.calibrationInput.foundationRawValue), format: .raw)
        try JSONEncoder().encode(fixture.technology).write(to: root.appending(path: "technology.json"))
        let technology = try await store.makeArtifactBinding(forProjectRelativePath: "technology.json", logicalID: "technology",
            role: .output, kind: .technology, format: .json)
        let original = [layout, source, document, configuration, calibration, technology]
        var declared = original
        if wrongDescriptor {
            declared[0] = try await store.makeArtifactBinding(forProjectRelativePath: "input.gds", logicalID: "layout",
                role: .input, kind: .layout, format: .gdsii)
            #expect(declared[0].reference.id == layout.reference.id)
            #expect(declared[0].reference != layout.reference)
        }
        let runID = "candidate-native"
        let commit = try await store.persistProjectArtifact(content: Data("candidate-commit".utf8), logicalID: "commit",
            relativePath: ArtifactRelativePath(segments: [".xcircuite", "candidate", "commit.json"]),
            descriptor: ArtifactDescriptor(role: .output, kind: .evidence, format: .json), mode: .immutable)
        let candidate = XcircuiteCandidateVerificationContext(runID: runID, stageID: "pex", evidenceType: "pex-result",
            candidateRevision: DesignRevisionReference(databaseID: try DesignDatabaseID(high: 90, low: 1),
                revisionID: DesignRevisionID(high: 90, low: 2)),
            semanticGraphDigest: try SHA256ContentDigester().digest(data: Data("native-candidate-graph".utf8)),
            commitReceipt: commit.reference, inputDeclarations: declared.map { .artifact($0.reference) },
            canonicalResultLogicalID: "pex-run-result", attestationLogicalID: "pex-candidate-attestation",
            maximumArtifactByteCount: 1_048_576)
        let contextBinding = try await store.persistProjectArtifact(content: JSONEncoder().encode(candidate),
            logicalID: XcircuiteCandidateVerificationContext.logicalID(for: "pex"),
            relativePath: ArtifactRelativePath(segments: [".xcircuite", "candidate", "context.json"]),
            descriptor: ArtifactDescriptor(role: .input, kind: .evidence, format: .json), mode: .immutable)
        let executor = PEXFlowStageExecutor.production(stageID: "pex", layoutInput: .artifact(layout), layoutFormat: .gds,
            sourceNetlistInput: .artifact(source), topCell: "TOP", corners: [.init(id: "tt")],
            technology: .input(.artifact(technology)), technologyByCorner: ["tt": .input(.artifact(technology))],
            nativeInput: native, backendSelection: .init(backendID: "native"))
        let runtime = try XcircuiteFlowRuntime(toolRegistry: ToolRegistry(), healthResults: [:], executors: [executor], workspaceStore: store)
        let result = try await runtime.run(request: FlowOperationRequest(workspaceID: try await workspaceID(store), runID: runID,
            intent: "Verify exact native candidate consumption", stages: [.init(stageID: "pex", displayName: "Extract candidate")],
            stageInputs: [.init(stageID: "pex", artifacts: [contextBinding] + declared)]))
        let stage = try #require(result.stages.first)
        if wrongDescriptor {
            #expect(result.status == .failed)
            #expect(stage.diagnostics.contains { $0.code == "PEX_CANDIDATE_INPUTS_MISMATCH" })
            #expect(!stage.artifacts.contains { $0.logicalID == "pex-run-result" || $0.logicalID == candidate.attestationLogicalID })
            #expect(!FileManager.default.fileExists(atPath: root.appending(path: ".xcircuite/runs/candidate-native/stages/pex/evidence/candidate-input-consumption.json").path))
        } else {
            #expect(result.status == .succeeded, "\(result)")
            try assertNative(loadPEXResult(stage, root: root))
            let binding = try #require(stage.artifacts.first { $0.logicalID == candidate.attestationLogicalID })
            let attestation = try JSONDecoder().decode(FlowCandidateStageAttestation.self,
                from: await store.loadArtifactContent(for: binding))
            try FlowCandidateStageAttestationValidator().validate(attestation)
            #expect(attestation.inputArtifacts == original.map(\.reference))
            #expect(attestation.inputArtifacts.filter { $0.id == technology.reference.id }.count == 1)
            #expect(attestation.candidateRevision == candidate.candidateRevision)
            let request = try loadRequest(stage, root: root)
            #expect(Set(request.executionInputArtifacts.map(\.id)).count == request.executionInputArtifacts.count)
            #expect(request.executionInputArtifacts.contains { $0.id == configuration.reference.id && $0.descriptor.role == .input })
            #expect(attestation.inputArtifacts.contains(configuration.reference))
            let ledger = try await store.loadRunLedger(runID: runID)
            #expect(ledger.stages.first?.artifacts.contains { $0.reference == binding.reference } == true)
            let canonical = try #require(stage.artifacts.first { $0.kind == .parasitics && $0.format == .spef })
            let raw = try #require(stage.artifacts.first { $0.logicalID == "spef-roundtrip-tt" })
            #expect(canonical.role == .primary)
            #expect(raw.role == .output)
            #expect(canonical.reference.id == raw.reference.id)
            #expect(canonical.reference != raw.reference)
            #expect(attestation.rawEvidence.contains(raw.reference))
            #expect(attestation.rawEvidence.filter { $0.id == raw.reference.id }.count == 1)
            #expect(!attestation.rawEvidence.contains(canonical.reference))
            let runResultBinding = try #require(stage.artifacts.first { $0.logicalID == "pex-run-result" })
            #expect(attestation.result == runResultBinding.reference)
            let selected = try await XcircuiteFlowInputReference.stageArtifact(.init(stageID: "pex",
                artifactID: canonical.logicalID, kind: .parasitics, format: .spef)).resolveArtifactReference(
                    projectRoot: root, runDirectory: root.appending(path: ".xcircuite/runs/candidate-native"),
                    infrastructure: store, artifactID: "selected-parasitics", kind: .parasitics, format: .spef)
            #expect(selected == canonical)
            #expect(ledger.stages.first?.artifacts.contains { $0.reference == canonical.reference } == true)
            let review = try await DefaultFlowRunReviewBundler(loader: store, persistence: store)
                .makeReviewBundle(runID: runID, workspaceID: workspaceID(store))
            #expect(review.artifacts.contains { $0.binding == canonical && $0.integrity?.status == .verified })
            let aliasResult = try FlowCandidateStageAttestation.contentAddressed(runID: attestation.runID, stageID: attestation.stageID,
                evidenceType: attestation.evidenceType, candidateRevision: attestation.candidateRevision,
                semanticGraphDigest: attestation.semanticGraphDigest, commitReceipt: attestation.commitReceipt,
                result: canonical.reference, rawEvidence: attestation.rawEvidence, inputArtifacts: attestation.inputArtifacts,
                status: attestation.status)
            do {
                try FlowCandidateStageAttestationValidator().validate(aliasResult)
                Issue.record("The canonical view cannot repeat producer raw evidence as a candidate result")
            } catch let error as FlowCandidateStageAttestationValidationError {
                guard case .resultRepeatedAsRawEvidence(let id) = error else {
                    Issue.record("Unexpected alias overlap rejection: \(error)"); return
                }
                #expect(id == canonical.reference.id)
            }

        }
    }

    @Test("Failed host run retries actual native extraction from captures", .timeLimit(.minutes(1)))
    func capturedNativeRetry() async throws {
        let root = try makeRoot()
        defer { remove(root) }
        let fixture = try NativePEXFlowFixture(root: root)
        let store = try await makeStore(root)
        let runtime = try XcircuiteFlowRuntime(toolRegistry: ToolRegistry(), healthResults: [:], executors: [
            PEXFlowStageExecutor(stageID: "pex", toolID: "pex-native", request: fixture.request, engine: CancelledNativeEngine()),
        ], workspaceStore: store)
        let failed = try await runtime.run(request: FlowOperationRequest(workspaceID: try await workspaceID(store),
            runID: "native-retry", intent: "Retain native failure and retry captures", stages: [.init(stageID: "pex", displayName: "Extract")]))
        #expect(failed.status == .failed)
        let previous = try loadPEXResult(try #require(failed.stages.first), root: root)
        let artifactStore = PEXArtifactStore(workspace: .init(baseURL: previous.manifestURL.deletingLastPathComponent().deletingLastPathComponent(),
                                                           runID: previous.runID))
        let captured = try artifactStore.loadRequest()
        try removeOriginals(fixture)
        let retry = try await DefaultPEXEngine.withDefaults().retryFailedCorners(captured, from: previous)
        try assertNative(retry)
        #expect(retry.resumedFromRunID == previous.runID)
        #expect(retry.requestHash == previous.requestHash)
    }

    @Test("Native selection rejects missing, unused and invalid corners", arguments: ["missing", "empty", "blank", "duplicate", "unused", "unbound", "selector"])
    func selectionAdmission(_ failure: String) throws {
        let dummy: XcircuiteFlowInputReference = .stageArtifact(.init(stageID: "generate", artifactID: "native", kind: .other, format: .json))
        var native: XcircuitePEXNativeInputSpec? = .init(referenceInput: dummy, configurationInput: dummy)
        var corners = [PEXCorner(id: "tt")]
        var backend = "native"
        switch failure {
        case "missing": native = nil
        case "empty": corners = []
        case "blank": corners = [.init(id: " ")]
        case "duplicate": corners.append(.init(id: "tt"))
        case "unused": backend = "magic"
        case "unbound": native?.configurationInput = .path("configuration.json")
        case "selector": native?.referenceInput = .stageArtifact(.init(stageID: "generate", kind: .other, format: .json))
        default: Issue.record("Unknown case")
        }
        let spec = XcircuiteFlowRuntimeSpec(executors: [.pex(.init(stageID: "pex", layoutPath: "input.gds", layoutFormat: .gds,
            sourceNetlistPath: "source.spice", topCell: "TOP", corners: corners,
            technology: .inline(TechnologyIR(processName: "admission", stack: [], logicalToPhysicalLayerMap: [:],
                vias: [], defaultExtractionRules: .default, backendHints: [:])), nativeInput: native,
            backendSelection: .init(backendID: backend)))])
        #expect(throws: PEXError.self) { try spec.validate() }
    }

    @Test("Native capture rejects altered, malformed, mismatched and outside inputs", .timeLimit(.minutes(1)),
          arguments: ["document-tamper", "malformed", "configuration-tamper", "location-mismatch", "calibration-tamper", "missing", "outside", "budget"])
    func captureAdmission(_ failure: String) async throws {
        let root = try makeRoot()
        var outsideRoot: URL?
        defer { remove(root); if let outsideRoot { remove(outsideRoot) } }
        let fixture = try NativePEXFlowFixture(root: root)
        let store = try await makeStore(root)
        var input = try await nativeSpec(fixture, store: store)
        let reference = try #require(fixture.request.nativeInput)
        let documentURL = root.appending(path: "native-reference.json")
        guard case .artifact(let documentBinding) = input.referenceInput,
              case .artifact(let configurationBinding) = input.configurationInput else {
            Issue.record("Native fixture must provide exact artifact bindings")
            return
        }
        switch failure {
        case "document-tamper": try Data("{}".utf8).write(to: documentURL)
        case "malformed":
            try Data("{}".utf8).write(to: documentURL)
            input.referenceInput = .artifact(try await store.makeArtifactBinding(forProjectRelativePath: "native-reference.json", kind: .other, format: .json))
        case "configuration-tamper": try Data("{}".utf8).write(to: reference.configurationURL)
        case "location-mismatch":
            let other = root.appending(path: "other.json")
            try Data(contentsOf: reference.configurationURL).write(to: other)
            input.configurationInput = .artifact(try await store.makeArtifactBinding(forProjectRelativePath: "other.json",
                kind: nativeConfigurationKind(), format: .json))
        case "calibration-tamper": try Data("changed".utf8).write(to: fixture.calibrationURL)
        case "missing": try FileManager.default.removeItem(at: fixture.calibrationURL)
        case "outside":
            let outside = try makeRoot()
            outsideRoot = outside
            let url = outside.appending(path: "calibration.bin")
            try fixture.calibrationBytes.write(to: url)
            let escaped = try reference.replacingLocations(configurationURL: reference.configurationURL,
                calibrations: [PEXCalibrationInput(artifactID: reference.calibrations[0].artifactID, url: url)])
            try JSONEncoder().encode(escaped).write(to: documentURL)
            input.referenceInput = .artifact(try await store.makeArtifactBinding(forProjectRelativePath: "native-reference.json", kind: .other, format: .json))
        case "budget":
            let bounded = try PEXNativeInputReference(configurationURL: reference.configurationURL, calibrations: reference.calibrations,
                                                       maximumConfigurationBytes: 1)
            try JSONEncoder().encode(bounded).write(to: documentURL)
            input.referenceInput = .artifact(try await store.makeArtifactBinding(forProjectRelativePath: "native-reference.json", kind: .other, format: .json))
        default: Issue.record("Unknown case")
        }
        _ = try await prepareTestRun(runID: "admission", store: store)
        let context = FlowExecutionContext(workspaceID: try await workspaceID(store), runID: "admission", infrastructure: store,
                                           toolRegistry: ToolRegistry(), healthResults: [:])
        do {
            _ = try await input.capture(context: context, stageID: "pex")
            Issue.record("Invalid native input was admitted: \(failure)")
        } catch let error as PEXError {
            #expect(["malformed", "calibration-tamper", "budget", "location-mismatch"].contains(failure))
            #expect(error.kind == .invalidInput)
        } catch let error as XcircuiteRuntimeError {
            switch (failure, error) {
            case ("document-tamper", .artifactReferenceByteCountMismatch):
                #expect(error == .artifactReferenceByteCountMismatch(path: "native-reference.json",
                    expected: Int64(documentBinding.reference.byteCount), actual: 2))
            case ("configuration-tamper", .artifactReferenceByteCountMismatch):
                #expect(error == .artifactReferenceByteCountMismatch(path: "configuration.json",
                    expected: Int64(configurationBinding.reference.byteCount), actual: 2))
            case ("missing", .inputReferenceMissing), ("outside", .invalidInputReference): break
            default: Issue.record("Unexpected admission error: \(error)")
            }
        } catch { Issue.record("Unexpected untyped admission failure: \(error)") }
        if failure == "document-tamper" || failure == "configuration-tamper" {
            #expect(!FileManager.default.fileExists(atPath: root.appending(path: ".xcircuite/runs/admission/stages/pex/inputs").path))
        }
        #expect(!FileManager.default.fileExists(atPath: root.appending(path: ".xcircuite/runs/admission/stages/pex/pex-request.json").path))
    }

    private func nativeSpec(_ fixture: NativePEXFlowFixture, store: XcircuiteWorkspaceStore) async throws -> XcircuitePEXNativeInputSpec {
        try JSONEncoder().encode(try #require(fixture.request.nativeInput)).write(to: fixture.root.appending(path: "native-reference.json"))
        return .init(referenceInput: .artifact(try await store.makeArtifactBinding(forProjectRelativePath: "native-reference.json",
                logicalID: "native-document", kind: .other, format: .json)),
            configurationInput: .artifact(try await store.makeArtifactBinding(forProjectRelativePath: "configuration.json",
                logicalID: "native-configuration", kind: nativeConfigurationKind(), format: .json)))
    }

    private func nativeConfigurationKind() throws -> ArtifactKind {
        try ArtifactKind(rawValue: PEXArtifactKind.nativeConfigurationInput.foundationRawValue)
    }
    private func assertNative(_ result: PEXRunResult) throws {
        #expect(result.status == .success, "\(result.artifactManifest.corners)")
        #expect(result.provenance.producer.identifier == "pex-native")
        #expect(result.artifactManifest.backendExecutions.first?.invocation.mode == .inProcess)
        let ir = try #require(result.cornerResults.first?.ir)
        #expect(abs(ir.elements.filter { $0.kind == .resistor }.reduce(0) { $0 + $1.value } - 0.02) < 1e-14)
        #expect(result.artifactManifest.artifacts(kind: .nativeConfigurationInput).contains { $0.availability == .available })
        #expect(result.artifactManifest.artifacts(kind: .calibrationInput).contains { $0.availability == .available })
    }
    private func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        return decoder
    }
    private func loadPEXResult(_ stage: FlowStageResult, root: URL) throws -> PEXRunResult {
        let binding = try #require(stage.artifacts.first { $0.artifactID == "pex-run-result" })
        return try decoder().decode(PEXRunResult.self, from: Data(contentsOf: root.appending(path: binding.path)))
    }
    private func loadRequest(_ stage: FlowStageResult, root: URL) throws -> PEXRunRequest {
        let binding = try #require(stage.artifacts.first { $0.artifactID == "pex-request" })
        return try decoder().decode(PEXRunRequest.self, from: Data(contentsOf: root.appending(path: binding.path)))
    }
    private func makeStore(_ root: URL) async throws -> XcircuiteWorkspaceStore {
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        return store
    }
    private func workspaceID(_ store: XcircuiteWorkspaceStore) async throws -> FlowWorkspaceID {
        let manifest = try await store.loadManifest()
        return try FlowWorkspaceID(rawValue: manifest.identity.projectID)
    }
    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "native-flow-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }
    private func remove(_ url: URL) {
        do { try FileManager.default.removeItem(at: url) } catch { Issue.record("Cleanup failed: \(error)") }
    }
    private func removeOriginals(_ fixture: NativePEXFlowFixture) throws {
        let profileURLs = fixture.request.processProfile?.primaryDeckPath.map { [URL(filePath: $0)] } ?? []
        for url in [fixture.request.layoutURL, fixture.request.sourceNetlistURL, fixture.calibrationURL,
                    try #require(fixture.request.nativeInput).configurationURL] + profileURLs {
            try FileManager.default.removeItem(at: url)
        }
    }
}

private struct NativeInputProducer: FlowStageExecutor {
    let stageID = "generate"
    let toolID = "native-fixture-generator"
    let artifacts: [FlowArtifactBinding]
    func execute(stage: FlowStageDefinition, context: FlowExecutionContext) async throws -> FlowStageResult {
        .init(stageID: stageID, status: .succeeded, artifacts: artifacts)
    }
}

private struct CancelledNativeEngine: PEXEngine.PEXRunning {
    func run(_ request: PEXRunRequest) async throws -> PEXRunResult {
        try await DefaultPEXEngine.withDefaults().run(request, cancellationCheck: { true })
    }
}
