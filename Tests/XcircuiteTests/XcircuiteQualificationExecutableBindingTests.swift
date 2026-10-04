import CircuiteFoundation
import CircuiteFoundationCrypto
import Foundation
import PEXEngine
import Testing
import ToolQualification

@testable import Xcircuite

@Suite("Xcircuite qualification executable binding", .timeLimit(.minutes(1)))
struct XcircuiteQualificationExecutableBindingTests {
    @Test func retainedRecordRejectsNewRequestedBuildAtUnchangedExecutablePath() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "XcircuiteQualificationExecutableBindingTests-\(UUID().uuidString)"
        )
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            do {
                try FileManager.default.removeItem(at: root)
            } catch {
                Issue.record("Failed to remove executable binding fixture: \(error)")
            }
        }

        // These files exercise image identity admission, not Magic or process qualification.
        let executable = root.appending(path: "qualification-tool")
        let originalBytes = Data("#!/bin/sh\n# original image\nexit 0\n".utf8)
        let replacementBytes = Data("#!/bin/sh\n# replacement image\nexit 0\n".utf8)
        try originalBytes.write(to: executable, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: executable.path(percentEncoded: false)
        )
        let originalDigest = try SHA256ContentDigester().digest(data: originalBytes)
        let selection = PEXBackendSelection(
            backendID: "magic",
            executablePath: executable.path(percentEncoded: false),
            expectedProducer: try ProducerIdentity(
                kind: .tool,
                identifier: "pex-magic",
                version: "binding-fixture-1",
                build: originalDigest.hexadecimalValue
            )
        )
        let spec = XcircuiteFlowRuntimeSpec(executors: [
            .pex(.init(
                stageID: "pex-image-binding",
                layoutPath: "unused.gds",
                layoutFormat: .gds,
                sourceNetlistPath: "unused.spice",
                topCell: "top",
                corners: [PEXCorner(id: "fixture-corner")],
                technology: .inline(TechnologyIR(
                    processName: "test_process",
                    stack: [TechnologyLayer(name: "M1", order: 0, material: "copper")],
                    logicalToPhysicalLayerMap: [:],
                    vias: [],
                    defaultExtractionRules: .default,
                    backendHints: [:]
                )),
                backendSelection: selection
            )),
        ])
        let baseDescriptor = try #require(spec.makeUnqualifiedToolBindings().descriptors.first)
        let reference = try await QualifiedToolFixtures.qualificationRecordReference(
            for: baseDescriptor,
            level: .smokeChecked,
            projectRoot: root
        )
        let attached = try spec.attachingQualificationRecord(
            reference,
            toStageID: "pex-image-binding"
        )
        let originalBindings = try await attached.makeToolBindings(projectRoot: root)
        let originalDescriptor = try #require(originalBindings.descriptors.first)
        #expect(originalDescriptor.toolID == baseDescriptor.toolID)
        #expect(originalDescriptor.trustProfile.level == .smokeChecked)
        #expect(originalDescriptor.environment.requiredAssets == [
            ToolAsset(path: executable.path(percentEncoded: false), kind: .executable,
                      sha256: originalDigest.hexadecimalValue),
        ])

        // The old record stays attached while the current request declares the new image digest.
        try replacementBytes.write(to: executable, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: executable.path(percentEncoded: false)
        )
        let observedDigest = try SHA256ContentDigester().digest(
            data: Data(contentsOf: executable)
        )
        #expect(observedDigest != originalDigest)
        var currentSpec = attached
        guard case .pex(var currentExecutor) = currentSpec.executors[0] else {
            Issue.record("Expected the PEX executable binding fixture")
            return
        }
        currentExecutor.backendSelection = PEXBackendSelection(
            backendID: selection.backendID,
            executablePath: selection.executablePath,
            expectedProducer: try ProducerIdentity(
                kind: .tool,
                identifier: "pex-magic",
                version: "binding-fixture-1",
                build: observedDigest.hexadecimalValue
            )
        )
        currentSpec.executors[0] = .pex(currentExecutor)
        let currentDescriptor = try #require(
            currentSpec.makeUnqualifiedToolBindings().descriptors.first
        )
        #expect(currentDescriptor.toolID == baseDescriptor.toolID)
        #expect(currentDescriptor.version == baseDescriptor.version)
        #expect(currentDescriptor.environment.executablePath == baseDescriptor.environment.executablePath)
        #expect(currentDescriptor.environment.requiredAssets == [
            ToolAsset(path: executable.path(percentEncoded: false), kind: .executable,
                      sha256: observedDigest.hexadecimalValue),
        ])
        #expect(currentExecutor.tool.qualificationRecord == reference)
        #expect(currentExecutor.backendSelection.expectedProducer?.build == observedDigest.hexadecimalValue)

        await #expect(throws: XcircuiteFlowRuntimeSpecError
            .qualificationRecordExecutionIdentityMismatch(toolID: baseDescriptor.toolID)) {
            _ = try await currentSpec.makeToolBindings(projectRoot: root)
        }
    }
}
