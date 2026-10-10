import CircuiteFoundation
import CircuiteFoundationCrypto
import CoreSpice
import CoreSpiceIO
import DesignFlowKernel
import Foundation
import PDKCore
import PDKProfileAdmission
import PDKSourceCapture
import PDKSpiceProfileInspection
import Testing
import ToolQualification
@testable import Xcircuite

struct ProfileFixture {
    let root: URL
    let store: XcircuiteWorkspaceStore
    let profile: ProfileExecutionProfileRequest
    let circuit: ProfileExecutionProfileRequest.Source
    let runID: String
    let context: FlowExecutionContext
    static let policy = "host.spice.profile.v1"
    static func make(deck: String = "charge\n.include \"model.sp\"\nR1 out 0 metal\nC1 out 0 1u\n.ic V(out)=2\n.tran 10u 100u UIC\n.end\n",
                     library: String = "* model\n.model metal R r=1k\n", logicalNames: [String] = ["metal"], runID: String = "profile-run", prepareRun: Bool = true, selectedSection: String? = nil) async throws -> Self {
        let root = FileManager.default.temporaryDirectory.appending(path: "profile-host-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        if prepareRun {
            let timestamp = Date()
            let run = try FlowRunManifest(runID: runID, status: .created,
                actor: .init(kind: .system, identifier: "profile-fixture"), createdAt: timestamp, updatedAt: timestamp)
            try await store.saveRunLedger(.init(runID: runID, runManifest: run, stages: []))
        }
        let rootID = try ArtifactRootID(rawValue: "xcircuite-project")
        let access = try ArtifactAccessBudget(maximumPageByteCount: 4096, maximumTotalByteCount: 10000000,
            maximumPageCount: 10000, maximumWorkUnitCount: 100000000, maximumDurationNanoseconds: 30000000000)
        let budget = try PDKAdmissionBudget(limits: Dictionary(uniqueKeysWithValues:
            PDKAdmissionResourceDimension.allCases.map { ($0, UInt64(100000000)) }), maximumElapsedNanoseconds: 30000000000)
        let resources = LocalPDKAdmissionResources(budget: budget); defer { resources.close() }
        func binding(_ bytes: Data, name: String, kind: ArtifactKind, format: ArtifactFormat) throws -> FlowArtifactBinding {
            try bytes.write(to: root.appending(path: name))
            let reference = try ArtifactReference(digest: SHA256ContentDigester().digest(data: bytes), byteCount: UInt64(bytes.count),
                descriptor: .init(role: .input, kind: kind, format: format))
            return try .init(logicalID: name.replacingOccurrences(of: ".", with: "-"), reference: reference,
                availability: .local(artifactID: reference.id, rootID: rootID, relativePath: .init(segments: [name])),
                producer: .init(kind: .library, identifier: "profile-fixture", version: "1"))
        }
        let model = try binding(Data(library.utf8), name: "model.sp", kind: .model, format: .spice)
        let source = try PDKProfileSource(sourceKey: "model", assetID: "model", reference: model.reference, logicalRoutes: ["model.sp"])
        let configuration = ParserConfiguration(resolveIncludes: true)
        let parserResources = try SPICESimulationResources(maximumLiveBytes: 10000000, maximumTemporaryBytes: 10000000,
            maximumWorkUnits: 100000000, maximumHashedBytes: 10000000)
        let environment = try SPICEPreprocessingEnvironment.empty(policyIdentity: policy, configuration: configuration,
            resources: parserResources, maximumPageByteCount: 4096)
        let manifestValue = try PDKManifest(processID: "profile-process", version: "1", assets: [
            .init(assetID: "model", role: .model, path: "model.sp", kind: .model, format: .spice,
                sha256: model.reference.digest.hexadecimalValue, byteCount: Int64(model.reference.byteCount))],
            crossViewMappings: [.init(mappingID: "models", view: .spice, assetID: "model", logicalNames: logicalNames)])
        let manifest = try binding(PDKManifestCodec.encode(manifestValue), name: "pdk.json", kind: .technology, format: .json)
        let requirement = try PDKViewRequirement(requirementID: "simulation", purposeID: "native", view: .spice, role: .model,
            assetIDs: ["model"], cornerIDs: [], selectedSection: selectedSection, isShared: true, allowsMultipleSources: false,
            demandedFactKinds: ["devices", "dependencyClosure"])
        let definitionValue = try PDKProfileDefinition(profileID: "native-profile", manifestReference: manifest.reference,
            processID: "profile-process", version: "1", requiredCornerIDs: [], requirements: [requirement], sources: [source],
            orderedSearchRoutes: [], dependencies: [], inspectionPolicyIdentity: policy, initialPreprocessingIdentity: environment.identity)
        let definition = try binding(PDKProfileCodec().encodeDefinition(definitionValue), name: "profile.json", kind: .report, format: .json)
        let admission = PDKProfileAdmissionRequest(definition: .init(reference: definition.reference, rootID: rootID,
            relativePath: try .init(segments: ["profile.json"]), budget: access), manifest: .init(reference: manifest.reference,
            rootID: rootID, relativePath: try .init(segments: ["pdk.json"]), budget: access),
            roots: [try .init(rootID: rootID, rootURL: root)], sources: [try .init(sourceKey: "model", logicalRoute: "model.sp",
                rootID: rootID, relativePath: .init(segments: ["model.sp"]), budget: access)], budget: budget, inspectionPolicyIdentity: policy)
        let registration = try PDKProfileInspectorRegistration(format: .spice, parserIdentity: LocalPDKSpiceProfileInspector.parserIdentity,
            policyIdentity: policy, inspector: LocalPDKSpiceProfileInspector(policyIdentity: policy))
        let admitted = try await LocalPDKProfileAdmitter(inspectors: [registration]).admit(admission, resources: resources)
        let profile = ProfileExecutionProfileRequest(definition: definition, manifest: manifest,
            sources: [.init(key: "model", logicalRoute: "model.sp", binding: model)], expectedProfileIdentity: admitted.claim.semanticSelectionDigest,
            requirementIDs: ["simulation"], cornerIDs: [], inspectionPolicyIdentity: policy,
            admissionBudget: budget, consumptionBudget: budget, accessBudget: access)
        let circuit = try binding(Data(deck.utf8), name: "circuit.sp", kind: .netlist, format: .spice)
        let identity = try await store.loadManifest().identity.projectID
        let context = FlowExecutionContext(workspaceID: try .init(rawValue: identity), runID: runID, infrastructure: store,
            toolRegistry: try .init(descriptors: []), healthResults: [:])
        return .init(root: root, store: store, profile: profile, circuit: .init(key: "circuit", logicalRoute: "circuit.sp", binding: circuit), runID: runID, context: context)
    }
    func request(settings: ProfileSPICESettings = .init(), expected: ContentDigest? = nil) -> ProfileSimulationRequest {
        .init(profile: profile, circuit: circuit, routes: [.init(parentKey: "circuit", childKey: "model", literalRoute: "model.sp", kind: "include")],
              settings: settings, expectedConfigurationIdentity: expected)
    }
    func write<Value: Encodable>(_ value: Value, name: String = "request.json") throws -> URL {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let url = root.appending(path: name); try encoder.encode(value).write(to: url); return url
    }
    func execute(_ request: ProfileSimulationRequest, executing: any SPICENativeExecuting = SPICENativeSimulation()) async throws -> FlowStageResult {
        let url = try write(request)
        return try await ProfileSimulationFlowStageExecutor(stageID: "simulation.profile", requestInput: .path(url.path), executing: executing)
            .execute(stage: .init(stageID: "simulation.profile", displayName: "Profile simulation"), context: context)
    }
    func decode<Value: Decodable>(_ type: Value.Type, stage: FlowStageResult, logicalID: String) async throws -> Value {
        let binding = try #require(stage.artifacts.first { $0.logicalID == logicalID })
        return try JSONDecoder().decode(type, from: await store.verifiedData(for: binding))
    }
    func remove() { do { try FileManager.default.removeItem(at: root) } catch { Issue.record(error) } }
}
