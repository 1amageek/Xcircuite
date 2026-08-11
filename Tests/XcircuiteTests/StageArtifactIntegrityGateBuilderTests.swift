import Foundation
import Testing
import CircuiteFoundation
import DesignFlowKernel
@testable import Xcircuite

@Suite("Stage artifact integrity gate")
struct StageArtifactIntegrityGateBuilderTests {
    @Test("default logical ID is valid, deterministic, and descriptor scoped")
    func derivesContentAddressedDefaultLogicalID() throws {
        let root = try makeTemporaryRoot()
        defer { removeTemporaryRoot(root) }
        let artifactURL = root.appending(path: "shared.json")
        try Data("shared".utf8).write(to: artifactURL)
        let secondArtifactURL = root.appending(path: "second-shared.json")
        try Data("shared".utf8).write(to: secondArtifactURL)
        let builder = StageArtifactReferenceBuilder()

        let input = try builder.reference(
            for: artifactURL,
            projectRoot: root,
            role: .input,
            kind: .report,
            format: .json
        )
        let output = try builder.reference(
            for: artifactURL,
            projectRoot: root,
            role: .output,
            kind: .report,
            format: .json
        )
        let repeatedOutput = try builder.reference(
            for: artifactURL,
            projectRoot: root,
            role: .output,
            kind: .report,
            format: .json
        )
        let secondOutput = try builder.reference(
            for: secondArtifactURL,
            projectRoot: root,
            role: .output,
            kind: .report,
            format: .json
        )

        #expect(input.reference.id == output.reference.id)
        #expect(input.logicalID != output.logicalID)
        #expect(output.logicalID == repeatedOutput.logicalID)
        #expect(output.reference == secondOutput.reference)
        #expect(output.logicalID != secondOutput.logicalID)
        #expect(input.logicalID.hasPrefix("artifact-"))
        #expect(input.logicalID.count == 73)
        try FlowIdentifierValidator().validate(input.logicalID, kind: .artifactID)
        try FlowIdentifierValidator().validate(output.logicalID, kind: .artifactID)
    }

    @Test
    func foundationDiagnosticsPreserveArtifactIdentity() async throws {
        let root = try makeTemporaryRoot()
        defer { removeTemporaryRoot(root) }

        let artifactPath = ".xcircuite/runs/run-1/report.json"
        let artifactURL = root.appending(path: artifactPath)
        try FileManager.default.createDirectory(
            at: artifactURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("before".utf8).write(to: artifactURL)

        let binding = try StageArtifactReferenceBuilder().reference(
            for: artifactURL,
            projectRoot: root,
            artifactID: "integrity-report",
            role: .output,
            kind: .report,
            format: .json
        )
        try Data("change".utf8).write(to: artifactURL)

        let builder = StageArtifactIntegrityGateBuilder()
        let diagnostics = builder.diagnostics(for: [binding], projectRoot: root)
        let diagnostic = try #require(diagnostics.first)

        #expect(diagnostic.code.rawValue == "ARTIFACT_INTEGRITY_SHA256_MISMATCH")
        #expect(diagnostic.artifactID == binding.reference.id)
        #expect(diagnostic.detail?.contains(binding.path) == true)
        #expect(builder.gate(for: [binding], projectRoot: root).status == .failed)
    }

    @Test
    func foundationGatePassesForMatchingArtifact() async throws {
        let root = try makeTemporaryRoot()
        defer { removeTemporaryRoot(root) }

        let artifactPath = ".xcircuite/runs/run-1/report.json"
        let artifactURL = root.appending(path: artifactPath)
        try FileManager.default.createDirectory(
            at: artifactURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("stable".utf8).write(to: artifactURL)

        let binding = try StageArtifactReferenceBuilder().reference(
            for: artifactURL,
            projectRoot: root,
            artifactID: "integrity-report",
            role: .output,
            kind: .report,
            format: .json
        )
        let gate = StageArtifactIntegrityGateBuilder().gate(for: [binding], projectRoot: root)

        #expect(gate.status == .passed)
        #expect(StageArtifactIntegrityGateBuilder().diagnostics(for: [binding], projectRoot: root).isEmpty)
    }

    private func makeTemporaryRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(
            path: UUID().uuidString,
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func removeTemporaryRoot(_ root: URL) {
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record("Failed to remove temporary root: \(error.localizedDescription)")
        }
    }
}
