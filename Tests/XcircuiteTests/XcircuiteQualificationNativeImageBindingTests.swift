import CircuiteFoundation
import DesignFlowKernel
import Foundation
import PEXEngine
import PEXNative
import Testing
import ToolQualification

@testable import Xcircuite

@Suite("Xcircuite qualification native image binding", .timeLimit(.minutes(1)))
struct XcircuiteQualificationNativeImageBindingTests {
    @Test func retainedRecordRejectsCurrentMeasuredNativeBuild() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "XcircuiteQualificationNativeImageBindingTests-\(UUID().uuidString)"
        )
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            do {
                try FileManager.default.removeItem(at: root)
            } catch {
                Issue.record("Failed to remove native image binding fixture: \(error)")
            }
        }
        let image = try NativePEXCodeImage.measure()
        let currentProducer = try ProducerIdentity(
            kind: .tool, identifier: "pex-native", version: "1.0.0",
            build: image.digest.hexadecimalValue
        )
        // This deliberately conflicting declared build is an integrity-gate fixture,
        // not an observation or a qualification of another loaded native image.
        let fixtureProducer = try ProducerIdentity(
            kind: .tool, identifier: "pex-native", version: currentProducer.version,
            build: String(repeating: image.digest.hexadecimalValue == String(repeating: "0", count: 64)
                          ? "1" : "0", count: 64)
        )
        #expect(fixtureProducer != currentProducer)
        let source = try NativePEXFlowFixture(root: root)
        // Exact upstream selectors satisfy the input schema; this test only binds
        // records and does not execute a stage or claim qualification of its geometry.
        let nativeInput = XcircuitePEXNativeInputSpec(
            referenceInput: .stageArtifact(.init(
                stageID: "inputs", artifactID: "native-reference", kind: .other, format: .json
            )),
            configurationInput: .stageArtifact(.init(
                stageID: "inputs", artifactID: "native-configuration",
                kind: try ArtifactKind(rawValue: PEXArtifactKind.nativeConfigurationInput.foundationRawValue),
                format: .json
            ))
        )
        let spec = XcircuiteFlowRuntimeSpec(executors: [.pex(.init(
            stageID: "native-image-binding", layoutPath: "input.gds", layoutFormat: .gds,
            sourceNetlistPath: "source.spice", topCell: source.request.topCell,
            corners: source.request.corners, technology: .inline(source.technology),
            nativeInput: nativeInput,
            backendSelection: .init(backendID: "native", expectedProducer: fixtureProducer)
        ))])
        let descriptor = try #require(spec.makeUnqualifiedToolBindings().descriptors.first)
        #expect(descriptor.environment.executionProducer == fixtureProducer)
        #expect(descriptor.environment.requiredAssets.isEmpty)
        let reference = try await QualifiedToolFixtures.qualificationRecordReference(
            for: descriptor, level: .smokeChecked, projectRoot: root
        )
        var attached = try spec.attachingQualificationRecord(reference, toStageID: "native-image-binding")
        let bindings = try await attached.makeToolBindings(projectRoot: root)
        #expect(try #require(bindings.descriptors.first).trustProfile.level == .smokeChecked)
        guard case .pex(var current) = attached.executors[0] else {
            Issue.record("Expected the native PEX binding fixture")
            return
        }
        current.backendSelection = .init(backendID: "native", expectedProducer: currentProducer)
        attached.executors[0] = .pex(current)
        #expect(current.backendSelection.executablePath == nil)
        #expect(current.tool.qualificationRecord == reference)

        await #expect(throws: XcircuiteFlowRuntimeSpecError
            .qualificationRecordExecutionIdentityMismatch(toolID: descriptor.toolID)) {
            _ = try await attached.makeToolBindings(projectRoot: root)
        }

        var missingProducerDescriptor = descriptor
        missingProducerDescriptor.environment.executionProducer = nil
        let missingRecordRoot = root.appending(path: "missing-producer-record")
        try FileManager.default.createDirectory(at: missingRecordRoot, withIntermediateDirectories: true)
        let missingProducerReference = try await QualifiedToolFixtures.qualificationRecordReference(
            for: missingProducerDescriptor, level: .smokeChecked, projectRoot: missingRecordRoot
        )
        let missingProducerRecord = try attached.attachingQualificationRecord(
            missingProducerReference, toStageID: "native-image-binding"
        )
        await #expect(throws: XcircuiteFlowRuntimeSpecError
            .qualificationRecordExecutionIdentityMismatch(toolID: descriptor.toolID)) {
            _ = try await missingProducerRecord.makeToolBindings(projectRoot: missingRecordRoot)
        }
    }
}
