import CircuiteFoundation
import DesignFlowKernel
import Foundation
import LogicIR
import LogicDesignSerialization
import PDKCore
import PDKDiscovery
import PDKSourceCapture
import PDKDesignDatabaseSchema
import PDKStandardViews
import PDKValidation
import PhysicalDesignCore
import Testing
import ToolQualification
@testable import Xcircuite

@Suite("Exact PDK identity handoff", .timeLimit(.minutes(1)))
struct PDKIdentityHandoffTests {
    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "pdk-handoff-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let fixtures = try #require(Bundle.module.url(forResource: "PDKKit", withExtension: nil))
        try FileManager.default.copyItem(at: fixtures, to: url.appending(path: "fixtures"))
        return url
    }
    private func cleanup(_ root: URL) {
        do { try FileManager.default.removeItem(at: root) }
        catch { Issue.record("Fixture cleanup failed: \(error)") }
    }
    private func context(_ root: URL, runID: String) async throws -> FlowExecutionContext {
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let run = try FlowRunManifest(runID: runID, status: .created,
            actor: FlowRunActor(kind: .system, identifier: "identity-test"), createdAt: timestamp, updatedAt: timestamp)
        try await store.saveRunLedger(FlowRunLedger(runID: runID, runManifest: run, stages: []))
        let manifest = try await store.loadManifest()
        return FlowExecutionContext(workspaceID: try FlowWorkspaceID(rawValue: manifest.identity.projectID),
            runID: runID, infrastructure: store, toolRegistry: ToolRegistry(), healthResults: [:])
    }
    private func binding(_ url: URL, root: URL, role: ArtifactRole = .input,
                         kind: ArtifactKind = .technology, format: ArtifactFormat = .json) throws -> FlowArtifactBinding {
        try StageArtifactReferenceBuilder().reference(for: url, projectRoot: root,
            artifactID: url.lastPathComponent, role: role, kind: kind, format: format)
    }
    @Test("all four native PDK stages preserve the supplied producer output reference", arguments: ["validation", "view", "rule", "oracle"])
    func nativeStagesPreserveIdentity(_ operation: String) async throws {
        let root = try root()
        defer { cleanup(root) }
        let context = try await context(root, runID: operation)
        let supplied = try binding(root.appending(path: "fixtures/valid-pdk/pdk.json"), root: root, role: .output)
        let input = XcircuiteFlowInputReference.artifact(supplied)
        let executor: any FlowStageExecutor
        switch operation {
        case "validation": executor = PDKValidationFlowStageExecutor.local(manifestInput: input)
        case "view": executor = PDKStandardViewInspectionFlowStageExecutor.local(manifestInput: input, assetID: "cells", format: .lef)
        case "rule": executor = PDKRuleDeckInspectionFlowStageExecutor.local(manifestInput: input, assetID: "rules")
        default: executor = PDKOracleFlowStageExecutor.local(manifestInput: input, oracleInput: .path("fixtures/standard-view-oracle.json"))
        }
        let result = try await executor.execute(stage: .init(stageID: executor.stageID, displayName: operation), context: context)
        #expect(result.status == .succeeded, "\(result.diagnostics)")
        let output = try #require(result.artifacts.first)
        #expect(await context.infrastructure.verifyArtifact(output).isVerified)
        let bytes = try await context.infrastructure.loadArtifactContent(for: output)
        let object = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let provenance = try #require(object["provenance"] as? [String: Any])
        let inputs = try JSONDecoder().decode([ArtifactReference].self,
            from: JSONSerialization.data(withJSONObject: try #require(provenance["inputs"])))
        #expect(inputs.contains(supplied.reference))
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        #expect(try await store.loadRunLedger(runID: operation).artifacts.contains(output))
    }
    @Test("database composition retains input identity and rejects a producer output")
    func databaseCompositionRetainsIdentity() async throws {
        let root = try root()
        defer { cleanup(root) }
        let url = root.appending(path: "fixtures/valid-pdk/pdk.json")
        let selected = try binding(url, root: root)
        let loaded = try await LocalPDKManifestLoader().discover(at: selected.localLocator(), relativeTo: root,
            captureBudget: PDKSourceCapturePolicy.defaultBudget)
        var assets: [String: ArtifactReference] = [:]
        for asset in loaded.manifest.assets {
            assets[asset.assetID] = try LocalPDKAssetResolver().resolve(asset, relativeTo: url).reference
        }
        let state = try PDKDatabaseProcessState(manifest: loaded.manifest, manifestArtifact: loaded.reference.manifest, assetArtifacts: assets)
        let retained = try PDKDatabaseCanonicalCodec.decode(PDKDatabaseCanonicalCodec.encode(state))
        #expect(retained.manifestArtifact == loaded.reference.manifest)
        for asset in retained.assets { #expect(asset.content == assets[asset.assetID]) }
        let output = try ArtifactReference(digest: loaded.reference.manifest.digest, byteCount: loaded.reference.manifest.byteCount,
            descriptor: ArtifactDescriptor(role: .output, kind: loaded.reference.manifest.kind, format: .json))
        #expect(throws: PDKDatabaseSchemaError.self) {
            try PDKDatabaseProcessState(manifest: loaded.manifest, manifestArtifact: output, assetArtifacts: assets)
        }
    }

    @Test("an existing binding cannot silently adopt replaced manifest bytes")
    func rejectsReplacedBoundSource() async throws {
        let root = try root()
        defer { cleanup(root) }
        let context = try await context(root, runID: "replaced")
        let url = root.appending(path: "fixtures/valid-pdk/pdk.json")
        let supplied = try binding(url, root: root, role: .output)
        var manifest = try PDKManifestCodec.decode(contentsOf: url)
        manifest.version = "replacement"
        try PDKManifestCodec.encode(manifest).write(to: url)
        let executor = PDKValidationFlowStageExecutor.local(manifestInput: .artifact(supplied))
        let result = try await executor.execute(stage: .init(stageID: executor.stageID, displayName: "replaced"), context: context)
        #expect(result.status == .failed)
        #expect(result.artifacts.isEmpty)
    }
    @Test("physical replacement uses admitted metadata and rejects a different process/version", arguments: ["same", "process", "version"])
    func physicalReplacement(_ change: String) async throws {
        let root = try root()
        defer { cleanup(root) }
        let context = try await context(root, runID: "physical-\(change)")
        let manifestURL = root.appending(path: "fixtures/valid-pdk/pdk.json")
        let original = try binding(manifestURL, root: root)
        let manifest = try PDKManifestCodec.decode(contentsOf: manifestURL)
        let designURL = root.appending(path: "design.json")
        try Data("{}".utf8).write(to: designURL)
        let design = try binding(designURL, root: root, kind: .netlist)
        let constraintsURL = root.appending(path: "constraints.sdc")
        try Data("create_clock -period 10 [get_ports clk]".utf8).write(to: constraintsURL)
        let constraints = try PhysicalDesignArtifactBinding(flowBinding: binding(constraintsURL, root: root, kind: .constraint, format: .sdc))
        let template = PhysicalDesignRequest(runID: context.runID,
            inputBindings: [try PhysicalDesignArtifactBinding(flowBinding: design), constraints, try PhysicalDesignArtifactBinding(flowBinding: original)],
            design: .init(artifact: design.reference, topDesignName: "TOP", designDigest: design.reference.digest.hexadecimalValue),
            constraints: constraints, requestedModeIDs: ["func"],
            pdk: try PDKReference(manifest: original.reference, manifestLocator: original.localLocator(), processID: manifest.processID, version: manifest.version),
            initialSnapshot: .init(topCell: "TOP", cells: [.init(id: "U1", master: "BUF", width: 1000, height: 1000)]))
        let requestURL = root.appending(path: "request.json")
        try JSONEncoder().encode(template).write(to: requestURL)
        var replacement = manifest
        if change == "process" { replacement.processID += "-different" }
        if change == "version" { replacement.version += "-different" }
        let replacementURL = root.appending(path: "replacement.json")
        try PDKManifestCodec.encode(replacement).write(to: replacementURL)
        let replacementBinding = try binding(replacementURL, root: root)
        let executor = PhysicalDesignFlowStageExecutor.local(stageID: "physical.floorplan",
            requestInput: .path(requestURL.path), pdkInput: .artifact(replacementBinding))
        let result = try await executor.execute(stage: .init(stageID: executor.stageID, displayName: "physical"), context: context)
        if change != "same" {
            #expect(result.status == .failed)
            #expect(result.artifacts.isEmpty)
            #expect(result.diagnostics.contains { $0.message.contains("process/version") })
        } else {
            #expect(result.status == .succeeded, "\(result.diagnostics)")
            let requestArtifact = try #require(result.artifacts.first { $0.artifactID == "physical.floorplan-request" })
            let saved = try JSONDecoder().decode(PhysicalDesignRequest.self, from: await context.infrastructure.loadArtifactContent(for: requestArtifact))
            #expect(saved.pdk.manifest == replacementBinding.reference)
            #expect(saved.pdk.processID == replacement.processID)
            for artifact in result.artifacts { #expect(await context.infrastructure.verifyArtifact(artifact).isVerified) }
            let resultArtifact = try #require(result.artifacts.first { $0.artifactID == "physical.floorplan-domain-result" })
            let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
            let native = try decoder.decode(PhysicalDesignResult.self, from: await context.infrastructure.loadArtifactContent(for: resultArtifact))
            #expect(native.provenance.inputs.contains(replacementBinding.reference))
        }
    }
}
