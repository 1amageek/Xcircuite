import CircuiteFoundation
import DesignFlowKernel
import Foundation
import Testing
import ToolQualification
import XcircuiteFlowCLISupport

@testable import Xcircuite

@Suite("Xcircuite qualification record integration", .timeLimit(.minutes(1)))
struct XcircuiteQualificationRecordIntegrationTests {
    @Test func attachmentStoresOnlyRecordReference() throws {
        let reference = try recordReference(id: "record-a", path: "qualification/a.json")
        let updated = try runtimeSpec().attachingQualificationRecord(reference, toStageID: "sim")

        guard case .coreSpiceSimulation(let executor) = updated.executors[0] else {
            Issue.record("Expected a simulation executor")
            return
        }
        #expect(executor.tool.qualificationRecord == reference)
    }

    @Test func attachmentRejectsUnknownStage() throws {
        let reference = try recordReference(id: "record-a", path: "qualification/a.json")

        #expect(throws: XcircuiteFlowRuntimeSpecError.missingRuntimeExecutorForRunStage("missing")) {
            _ = try runtimeSpec().attachingQualificationRecord(reference, toStageID: "missing")
        }
    }

    @Test func unqualifiedBindingCannotSelfDeclareTrust() throws {
        let bindings = try runtimeSpec().makeUnqualifiedToolBindings()
        let descriptor = try #require(bindings.descriptors.first)
        let health = try #require(bindings.healthResults[descriptor.toolID])

        #expect(descriptor.trustProfile.level == .unknown)
        #expect(descriptor.trustProfile.evidence.isEmpty)
        #expect(health.status == .notChecked)
    }

    @Test func conflictingRecordReferencesFailClosed() async throws {
        let first = try recordReference(id: "record-a", path: "qualification/a.json")
        let second = try recordReference(id: "record-b", path: "qualification/b.json")
        let spec = XcircuiteFlowRuntimeSpec(executors: [
            .coreSpiceSimulation(.init(
                stageID: "sim-a",
                netlistPath: "a.cir",
                tool: XcircuiteFlowToolSpec(qualificationRecord: first)
            )),
            .coreSpiceSimulation(.init(
                stageID: "sim-b",
                netlistPath: "b.cir",
                tool: XcircuiteFlowToolSpec(qualificationRecord: second)
            )),
        ])

        await #expect(throws: XcircuiteFlowRuntimeSpecError.conflictingQualificationRecord(
            toolID: "corespice"
        )) {
            _ = try await spec.makeToolBindings(projectRoot: URL(filePath: "/tmp/xcircuite-record-conflict"))
        }
    }

    @Test func recordReferenceRoundTripsThroughRuntimeJSON() throws {
        let reference = try recordReference(id: "record-a", path: "qualification/a.json")
        let spec = try runtimeSpec().attachingQualificationRecord(reference, toStageID: "sim")
        let decoded = try JSONDecoder().decode(
            XcircuiteFlowRuntimeSpec.self,
            from: JSONEncoder().encode(spec)
        )

        #expect(decoded == spec)
    }

    @Test func descriptorFactoryAlwaysStartsUnqualified() {
        let descriptor = SignoffToolDescriptors.coreSpiceSimulation()

        #expect(descriptor.trustProfile.level == .unknown)
        #expect(descriptor.trustProfile.evidence.isEmpty)
    }

    @Test func attachQualificationRecordCLIValidatesCanonicalRecordReference() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "XcircuiteQualificationRecordIntegrationTests-\(UUID().uuidString)"
        )
        defer { removeTemporaryRoot(root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let unqualifiedSpec = runtimeSpec()
        let descriptor = try #require(unqualifiedSpec.makeUnqualifiedToolBindings().descriptors.first)
        let reference = try await QualifiedToolFixtures.qualificationRecordReference(
            for: descriptor,
            level: .smokeChecked,
            projectRoot: root
        )
        let runtimeURL = root.appending(path: "runtime.json")
        let referenceURL = root.appending(path: "qualification-record-reference.json")
        let attachedRuntimeURL = root.appending(path: "runtime-qualified.json")
        try writeJSON(unqualifiedSpec, to: runtimeURL)
        try writeJSON(reference, to: referenceURL)

        _ = try await XcircuiteFlowCLICommand.run(arguments: [
            "attach-qualification-record",
            "--project-root", root.path(percentEncoded: false),
            "--runtime-config", runtimeURL.path(percentEncoded: false),
            "--stage-id", "sim",
            "--record-reference", referenceURL.path(percentEncoded: false),
            "--out", attachedRuntimeURL.path(percentEncoded: false),
        ])

        let attachedSpec = try XcircuiteFlowRuntimeSpec.load(from: attachedRuntimeURL)
        guard case .coreSpiceSimulation(let executor) = attachedSpec.executors[0] else {
            Issue.record("Expected a simulation executor")
            return
        }
        #expect(executor.tool.qualificationRecord == reference)
        _ = try await attachedSpec.makeRuntime(projectRoot: root)
    }

    @Test func qualifiedRunRequirementFixturesDecodeCurrentSchema() throws {
        for name in ["qualified-evidence-run.json", "qualified-signoff-run.json"] {
            let runSpec = try XcircuiteFlowRunSpec.load(from: fixtureURL(name))
            #expect(runSpec.schemaVersion == XcircuiteFlowRunSpec.currentSchemaVersion)
            #expect(runSpec.stages.allSatisfy {
                $0.requiredTool?.requiredQualifiedEvidenceKinds.isEmpty == false
            })
        }
    }

    @Test func corpusAndOracleRetainIndependentModelFreePhases() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "qualification-phases-\(UUID().uuidString)")
        defer { removeTemporaryRoot(root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let descriptor = try #require(runtimeSpec().makeUnqualifiedToolBindings().descriptors.first)
        let record = try await QualifiedToolFixtures.qualificationRecord(for: descriptor, level: .oracleChecked, projectRoot: root)
        let folder = root.appending(path: "qualification/test-fixtures")
        let corpus = try ToolCorpusQualificationResult.decodeCanonical(from: Data(contentsOf: folder.appending(path: "corespice-corpus.json")))
        let oracle = try ToolOracleQualificationResult.decodeCanonical(from: Data(contentsOf: folder.appending(path: "corespice-oracle.json")))
        let primary = try ToolQualificationCaseExecution.decodeCanonical(from: Data(contentsOf: folder.appending(path: "corespice-primary-original.json")))
        let independent = try ToolQualificationCaseExecution.decodeCanonical(from: Data(contentsOf: folder.appending(path: "corespice-oracle-original.json")))
        #expect(primary.producer.version == corpus.scope.toolVersion)
        #expect(primary.phaseIDs == ["fixture"])
        #expect(primary.metricPhaseIDs == ["pass": ["fixture"]])
        #expect(primary.modelReceiptArtifacts.isEmpty)
        #expect(independent.modelReceiptArtifacts.isEmpty)
        #expect(primary.executionID != independent.executionID)
        #expect(corpus.cases[0].originalExecutionArtifact == oracle.cases[0].primary.originalExecutionArtifact)
        #expect(oracle.cases[0].primary.originalExecutionArtifact != oracle.cases[0].oracle.originalExecutionArtifact)
        #expect(record.descriptor.trustProfile.processQualification == nil)
    }

    @Test(arguments: ["primary-original", "oracle-original"], ["missing", "altered"])
    func refusesInvalidOriginalQualification(_ name: String, _ failure: String) async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "qualification-refusal-\(UUID().uuidString)")
        defer { removeTemporaryRoot(root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let descriptor = try #require(runtimeSpec().makeUnqualifiedToolBindings().descriptors.first)
        let reference = try await QualifiedToolFixtures.qualificationRecordReference(for: descriptor, level: .oracleChecked, projectRoot: root)
        let url = root.appending(path: "qualification/test-fixtures/corespice-\(name).json")
        if failure == "missing" {
            try FileManager.default.removeItem(at: url)
        } else {
            var bytes = try Data(contentsOf: url)
            bytes[0] ^= 1
            try bytes.write(to: url, options: .atomic)
        }
        let spec = try runtimeSpec().attachingQualificationRecord(reference, toStageID: "sim")
        do {
            _ = try await spec.makeToolBindings(projectRoot: root)
            Issue.record("Invalid original qualification was admitted")
        } catch let error as XcircuiteFlowRuntimeSpecError {
            guard case .invalidQualificationRecord(let toolID, _) = error else {
                Issue.record("Unexpected runtime refusal: \(error)")
                return
            }
            #expect(toolID == descriptor.toolID)
        }
    }

    private func runtimeSpec() -> XcircuiteFlowRuntimeSpec {
        XcircuiteFlowRuntimeSpec(executors: [
            .coreSpiceSimulation(.init(stageID: "sim", netlistPath: "input.cir")),
        ])
    }

    private func recordReference(id: String, path: String) throws -> FlowArtifactBinding {
        let reference = try ArtifactReference(
            digest: ContentDigest(
                algorithm: .sha256,
                hexadecimalValue: String(
                    repeating: id == "record-a" ? "a" : "b",
                    count: 64
                )
            ),
            byteCount: 1,
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            )
        )
        return try FlowArtifactBinding(
            logicalID: id,
            reference: reference,
            availability: .local(
                artifactID: reference.id,
                rootID: XcircuiteWorkspaceStore.workspaceArtifactRootID,
                relativePath: ArtifactRelativePath(
                    segments: path.split(separator: "/").map(String.init)
                )
            ),
            producer: ProducerIdentity(
                kind: .engine,
                identifier: "tool-qualification",
                version: "1"
            )
        )
    }

    private func fixtureURL(_ name: String) throws -> URL {
        guard let url = Bundle.module.url(
            forResource: name,
            withExtension: nil,
            subdirectory: "Fixtures/FlowRuntime"
        ) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return url
    }

    private func writeJSON<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: url, options: .atomic)
    }

    private func removeTemporaryRoot(_ root: URL) {
        guard FileManager.default.fileExists(atPath: root.path(percentEncoded: false)) else {
            return
        }
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record("Failed to remove temporary root: \(error)")
        }
    }
}
