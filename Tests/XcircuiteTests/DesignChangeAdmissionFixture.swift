import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import LogicDesignSerialization
import LogicIR
import Testing
import Xcircuite
import XcircuiteFlowCLISupport

/// A project prepared with public commands, as an author without Swift access would.
struct DesignChangeAdmissionFixture {
    let root: URL
    let store: XcircuiteWorkspaceStore
    let runID = "authored-change"
    let runtimeSpec: XcircuiteFlowRuntimeSpec
    let runtimeURL: URL
    let input: FlowArtifactBinding
    let operationKey: XcircuiteOperationKey
    let registration: XcircuiteMutationRegistration

    static func make() async throws -> Self {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "DesignChangeAdmission-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let project = ["--project-root", root.path(percentEncoded: false)]
        _ = try await XcircuiteFlowCLICommand.run(arguments: ["initialize-workspace"] + project)
        _ = try await XcircuiteFlowCLICommand.run(arguments: ["create-run"] + project + [
            "--run-id", "authored-change", "--author", "test-agent",
            "--author-kind", "agent", "--intent", "Replace the RTL.",
        ])
        let designURL = root.appending(path: "design.json")
        try JSONEncoder().encode(RTLDesign(
            topModuleName: "top",
            modules: [RTLModule(id: "module-top", name: "top")]
        )).write(to: designURL, options: .atomic)
        let retained = try await XcircuiteFlowCLICommand.run(
            arguments: ["retain-run-input"] + project + [
                "--run-id", "authored-change",
                "--input", designURL.path(percentEncoded: false),
                "--logical-id", "canonical-rtl", "--kind", "rtl", "--format", "json",
            ]
        )
        let runtimeSpec = XcircuiteFlowRuntimeSpec(executors: [
            .rtlVerification(.init(
                analysis: .lint,
                rtlInput: .path("inputs/top.sv"),
                pdkInput: .path("inputs/pdk.json"),
                topModuleName: "top"
            )),
            .logicSynthesis(.init(requestPath: "inputs/synthesis-request.json")),
        ])
        let runtimeURL = root.appending(path: "runtime.json")
        try JSONEncoder().encode(runtimeSpec).write(to: runtimeURL, options: .atomic)
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let key = XcircuiteCanonicalMutationRegistrations.operationKey(
            for: try DesignFacetID(rawValue: "logic.rtl")
        )
        let registry = try runtimeSpec.makeOperationRegistry(mutationInputReader: store)
        return Self(
            root: root,
            store: store,
            runtimeSpec: runtimeSpec,
            runtimeURL: runtimeURL,
            input: try JSONDecoder().decode(FlowArtifactBinding.self, from: Data(retained.utf8)),
            operationKey: key,
            registration: try #require(registry.mutationRegistration(for: key))
        )
    }

    var artifactStore: XcircuiteDesignChangeArtifactStore {
        get throws {
            XcircuiteDesignChangeArtifactStore(
                workspaceStore: store,
                operationRegistry: try runtimeSpec.makeOperationRegistry(mutationInputReader: store)
            )
        }
    }

    /// Whether admission wrote anything for this run.
    var hasStoredChange: Bool {
        FileManager.default.fileExists(
            atPath: root.appending(path: ".xcircuite/runs/\(runID)/design-changes")
                .path(percentEncoded: false)
        )
    }

    /// Returns a valid change after applying `edit` to its JSON object.
    func document(
        maximumPayloadByteCount: UInt64 = 1_048_576,
        _ edit: (inout [String: Any]) throws -> Void = { _ in }
    ) throws -> Data {
        let digest = try SHA256ContentDigester().digest(data: Data("evidence".utf8))
        let databaseID = try DesignDatabaseID(high: 910, low: 1)
        let change = XcircuiteDesignChange(
            changeID: "replace-rtl",
            runID: runID,
            author: FlowRunActor(kind: .agent, identifier: "test-agent"),
            basis: [input],
            mutationInputArtifact: input,
            editScope: try XcircuiteDesignEditScope(
                targetMountID: XcircuiteDatabaseMountID(rawValue: "design"),
                databaseID: databaseID,
                baseRevision: DesignRevisionReference(
                    databaseID: databaseID,
                    revisionID: DesignRevisionID(high: 910, low: 2)
                ),
                dependencyRootDigest: digest,
                semanticGraphDigest: digest,
                resolutionEvidenceDigest: digest,
                operationID: DesignDatabaseOperationID(rawValue: "replace-rtl"),
                budget: XcircuiteDesignEditBudget(
                    maximumPayloadByteCount: maximumPayloadByteCount,
                    maximumPrimitiveMutationCount: 64,
                    maximumValidationWorkUnitCount: 64
                )
            ),
            operationKey: operationKey,
            handlerVersion: registration.registration.handlerVersion,
            inputSchemaID: registration.inputSchemaID,
            verificationRequirements: registration.requiredVerification
        )
        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(change)) as? [String: Any]
        )
        try edit(&object)
        return try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    }

    /// Submits `content` through the command line.
    func submit(_ content: Data) async throws -> String {
        let url = root.appending(path: "change.json")
        try content.write(to: url, options: .atomic)
        return try await XcircuiteFlowCLICommand.run(arguments: [
            "submit-design-change",
            "--project-root", root.path(percentEncoded: false),
            "--run-id", runID,
            "--change", url.path(percentEncoded: false),
            "--runtime-config", runtimeURL.path(percentEncoded: false),
        ])
    }
}
