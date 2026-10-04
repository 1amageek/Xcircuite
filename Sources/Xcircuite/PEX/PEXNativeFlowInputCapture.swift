import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation
import PEXEngine

enum PEXNativeFlowInputCapture {
    static func validateSelection(backendID: String, corners: [PEXCorner], hasNativeInput: Bool) throws {
        guard backendID == "native" else {
            guard !hasNativeInput else { throw PEXError.invalidInput("Native PEX input requires backend native") }
            return
        }
        let ids = corners.map { $0.id.value }
        guard hasNativeInput, !ids.isEmpty,
              ids.allSatisfy({ !$0.isEmpty && $0 == $0.trimmingCharacters(in: .whitespacesAndNewlines) }),
              Set(ids).count == ids.count else {
            throw PEXError.invalidInput("Native PEX requires explicit native input and nonempty unique corner IDs")
        }
    }

    static func requireIdentity(_ data: Data, expected: ArtifactID) throws {
        let digest = try SHA256ContentDigester().digest(data: data)
        guard digest == expected.digest, UInt64(data.count) == expected.byteCount else {
            throw PEXError.invalidInput("Native PEX input bytes do not match their exact declared artifact identity")
        }
    }

    static func capture(_ reference: PEXNativeInputReference, configurationBinding: FlowArtifactBinding? = nil,
                        context: FlowExecutionContext, stageID: String) async throws
        -> (reference: PEXNativeInputReference, artifacts: [FlowArtifactBinding], consumedReferences: [ArtifactReference]) {
        let root = try context.xcircuiteProjectRoot()
        let runDirectory = try context.xcircuiteRunDirectory()
        func sourceURL(_ url: URL) async throws -> URL {
            guard url.isFileURL else { throw PEXError.invalidInput("Native PEX input must be a local file") }
            return try await XcircuiteFlowInputReference.path(url.path(percentEncoded: false)).resolveExisting(
                projectRoot: root, runDirectory: runDirectory, infrastructure: context.infrastructure
            )
        }
        try await context.checkCancellation()
        let configurationKind = try ArtifactKind(rawValue: PEXArtifactKind.nativeConfigurationInput.foundationRawValue)
        let configurationData = try PEXBoundedInputReader().read(
            try await sourceURL(reference.configurationURL), maximumBytes: reference.maximumConfigurationBytes
        )
        let originalConfiguration: ArtifactReference
        if let configurationBinding {
            try requireIdentity(configurationData, expected: configurationBinding.reference.id)
            originalConfiguration = configurationBinding.reference
        } else {
            originalConfiguration = ArtifactReference(
                id: try ArtifactID(digest: SHA256ContentDigester().digest(data: configurationData), byteCount: UInt64(configurationData.count)),
                descriptor: ArtifactDescriptor(role: .input, kind: configurationKind, format: .json)
            )
        }
        let configuration = try await context.persistArtifact(
            configurationData, artifactID: "pex-native-configuration-input", stageID: stageID, directory: "inputs",
            fileName: "native-configuration.json", role: .input,
            kind: try ArtifactKind(rawValue: PEXArtifactKind.nativeConfigurationInput.foundationRawValue),
            format: .json, mode: .immutable
        )
        var artifacts = [configuration]
        var consumedReferences = [originalConfiguration]
        var calibrations: [PEXCalibrationInput] = []
        for calibration in reference.calibrations {
            try await context.checkCancellation()
            let data = try PEXBoundedInputReader().read(
                try await sourceURL(calibration.url), maximumBytes: Int(calibration.artifactID.byteCount)
            )
            try requireIdentity(data, expected: calibration.artifactID)
            consumedReferences.append(ArtifactReference(id: calibration.artifactID, descriptor: ArtifactDescriptor(
                role: .input, kind: try ArtifactKind(rawValue: PEXArtifactKind.calibrationInput.foundationRawValue), format: .raw
            )))
            let captured = try await context.persistArtifact(
                data, artifactID: "pex-native-\(calibration.recordID)", stageID: stageID, directory: "inputs",
                fileName: "\(calibration.recordID).bin", role: .input,
                kind: try ArtifactKind(rawValue: PEXArtifactKind.calibrationInput.foundationRawValue), format: .raw, mode: .immutable
            )
            artifacts.append(captured)
            calibrations.append(PEXCalibrationInput(
                artifactID: calibration.artifactID,
                url: try captured.localLocator().location.resolvedFileURL(relativeTo: root)
            ))
        }
        return (
            try reference.replacingLocations(
                configurationURL: configuration.localLocator().location.resolvedFileURL(relativeTo: root),
                calibrations: calibrations
            ), artifacts, consumedReferences
        )
    }
}
