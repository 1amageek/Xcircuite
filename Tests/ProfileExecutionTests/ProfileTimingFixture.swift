import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation
import PDKCore
import PDKProfileAdmission
import STAEngine
import Testing
import TimingCore
import TimingPDKProfileInspection
@testable import Xcircuite

struct ProfileTimingFixture {
    let root: URL
    let store: XcircuiteWorkspaceStore
    let context: FlowExecutionContext
    let request: ProfileSTARequest
    static func make(runID: String = "timing-profile") async throws -> Self {
        let root = FileManager.default.temporaryDirectory.appending(path: "profile-sta-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let timestamp = Date()
        let run = try FlowRunManifest(runID: runID, status: .created,
            actor: .init(kind: .system, identifier: "profile-fixture"), createdAt: timestamp, updatedAt: timestamp)
        try await store.saveRunLedger(.init(runID: runID, runManifest: run, stages: []))
        let timingRoot = try ArtifactRootID(rawValue: TimingArtifactBinding.workspaceRootIdentifier)
        func bind(_ bytes: Data, _ name: String, _ kind: ArtifactKind, _ format: ArtifactFormat) throws -> TimingArtifactBinding {
            try bytes.write(to: root.appending(path: name))
            let reference = try ArtifactReference(digest: SHA256ContentDigester().digest(data: bytes), byteCount: UInt64(bytes.count),
                descriptor: .init(role: .input, kind: kind, format: format))
            return try .init(reference: reference, availability: .local(artifactID: reference.id,
                rootID: timingRoot, relativePath: .init(segments: [name])))
        }
        func flow(_ input: TimingArtifactBinding, _ id: String) throws -> FlowArtifactBinding {
            try .init(logicalID: id, reference: input.reference, availability: input.availability,
                producer: .init(kind: .library, identifier: "timing-profile-fixture", version: "1"))
        }
        let corpus = try #require(Bundle.module.resourceURL).appending(path: "Fixtures")
        let design = try bind(Data(contentsOf: corpus.appending(path: "timing-design.json")), "design.json", .netlist, .json)
        let constraints = try bind(Data(contentsOf: corpus.appending(path: "timing-constraints.sdc")), "constraints.sdc", .constraints, .sdc)
        let text = try String(contentsOf: corpus.appending(path: "timing-library.lib"), encoding: .utf8)
            .replacingOccurrences(of: "time_unit", with: "operating_conditions (named) { process : 1; voltage : 1; temperature : 25; }\n time_unit")
        var pdk = try PDKManifestCodec.decode(data: Data(contentsOf: corpus.appending(path: "timing-pdk.json")))
        let asset = pdk.assets[0], corner = pdk.corners[0], mapping = pdk.crossViewMappings[0]
        pdk.assets = []; pdk.corners = []; pdk.crossViewMappings = []
        var libraries: [TimingLibraryReference] = []
        for id in ["typical", "slow"] {
            let bytes = Data((id == "slow" ? text.replacingOccurrences(of: "values (\"1.0\")", with: "values (\"3.0\")") : text).utf8)
            let source = try bind(bytes, id + ".lib", .model, .liberty)
            libraries.append(.init(artifact: source, cornerIDs: [id]))
            var a = asset; a.assetID = id; a.path = id + ".lib"; a.cornerIDs = [id]
            a.sha256 = source.digest.hexadecimalValue; a.byteCount = Int64(bytes.count)
            var c = corner; c.cornerID = id; c.assetIDs = [id]; c.viewMappings = ["liberty": id]
            var m = mapping; m.mappingID = id; m.assetID = id; m.cornerIDs = [id]
            pdk.assets.append(a); pdk.corners.append(c); pdk.crossViewMappings.append(m)
        }
        let manifest = try bind(PDKManifestCodec.encode(pdk), "pdk.json", .technology, .json)
        let policy = "host.liberty.profile.v1"
        let definition = try PDKProfileDefinition(profileID: "timing-profile", manifestReference: manifest.reference,
            processID: "fixture-process", version: "1", requiredCornerIDs: ["typical", "slow"],
            requirements: try ["typical", "slow"].map { try .init(requirementID: $0, purposeID: "sta", view: .liberty,
                role: .model, assetIDs: [$0], cornerIDs: [$0], selectedSection: nil, isShared: false,
                allowsMultipleSources: false, demandedFactKinds: ["cells", "pins", "dependencyClosure"]) },
            sources: try libraries.map { try .init(sourceKey: $0.cornerIDs[0], assetID: $0.cornerIDs[0],
                reference: $0.artifact.reference, logicalRoutes: [$0.cornerIDs[0] + ".lib"]) },
            orderedSearchRoutes: [], dependencies: [], inspectionPolicyIdentity: policy, initialPreprocessingIdentity: "environment.empty.v1")
        let definitionBinding = try bind(PDKProfileCodec().encodeDefinition(definition), "profile.json", .report, .json)
        let access = try ArtifactAccessBudget(maximumPageByteCount: 4096, maximumTotalByteCount: 10000000,
            maximumPageCount: 10000, maximumWorkUnitCount: 100000000, maximumDurationNanoseconds: 30000000000)
        let budget = try PDKAdmissionBudget(limits: Dictionary(uniqueKeysWithValues: PDKAdmissionResourceDimension.allCases.map {
            ($0, UInt64(100000000)) }), maximumElapsedNanoseconds: 30000000000)
        let session = TimingPDKProfileInspectionSession(limits: try .init(maximumNestingDepth: 64))
        let admitted: AdmittedPDKProfile
        do {
            admitted = try await LocalPDKProfileAdmitter(inspectors: [.init(format: .liberty,
                parserIdentity: TimingInspectedLibertySources.parserIdentity, policyIdentity: policy, inspector: session)]).admit(
                    .init(definition: .init(reference: definitionBinding.reference, rootID: timingRoot,
                        relativePath: .init(segments: ["profile.json"]), budget: access),
                        manifest: .init(reference: manifest.reference, rootID: timingRoot, relativePath: .init(segments: ["pdk.json"]), budget: access),
                        roots: [.init(rootID: timingRoot, rootURL: root)], sources: try libraries.map {
                            try .init(sourceKey: $0.cornerIDs[0], logicalRoute: $0.cornerIDs[0] + ".lib", rootID: timingRoot,
                                relativePath: .init(segments: [$0.cornerIDs[0] + ".lib"]), budget: access)
                        }, budget: budget, inspectionPolicyIdentity: policy))
        } catch { await session.shutdown(); throw error }
        await session.shutdown()
        let profile = ProfileExecutionProfileRequest(definition: try flow(definitionBinding, "profile"), manifest: try flow(manifest, "manifest"),
            sources: try libraries.map { .init(key: $0.cornerIDs[0], logicalRoute: $0.cornerIDs[0] + ".lib", binding: try flow($0.artifact, $0.cornerIDs[0])) },
            expectedProfileIdentity: admitted.claim.semanticSelectionDigest, requirementIDs: ["typical", "slow"], cornerIDs: ["typical", "slow"],
            inspectionPolicyIdentity: policy, admissionBudget: budget, consumptionBudget: budget, accessBudget: access)
        let sta = try STARequest(runID: runID, design: design, topDesignName: "top", libraries: libraries,
            constraints: constraints, requestedModeIDs: [], requestedCornerIDs: ["typical", "slow"], pdkManifest: manifest,
            processID: "fixture-process", pdkVersion: "1", maxPaths: 20)
        let projectID = try await store.loadManifest().identity.projectID
        let context = FlowExecutionContext(workspaceID: try .init(rawValue: projectID), runID: runID, infrastructure: store,
            toolRegistry: try .init(descriptors: []), healthResults: [:])
        return .init(root: root, store: store, context: context, request: .init(profile: profile, request: sta))
    }
    func execute(executing: (any STAPreparedExecuting)? = nil) async throws -> FlowStageResult {
        let url = root.appending(path: "request.json"); try JSONEncoder().encode(request).write(to: url)
        return try await ProfileSTAFlowStageExecutor(stageID: "sta.profile", requestInput: .path(url.path), executing: executing)
            .execute(stage: .init(stageID: "sta.profile", displayName: "Profile timing"), context: context)
    }
    func remove() { do { try FileManager.default.removeItem(at: root) } catch { Issue.record(error) } }
}
