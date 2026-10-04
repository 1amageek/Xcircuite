import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation
import PEXEngine

/// Binds the Core reference document and its configuration to separate exact flow inputs.
public struct XcircuitePEXNativeInputSpec: Sendable, Hashable, Codable {
    public var referenceInput: XcircuiteFlowInputReference
    public var configurationInput: XcircuiteFlowInputReference

    public init(referenceInput: XcircuiteFlowInputReference, configurationInput: XcircuiteFlowInputReference) {
        self.referenceInput = referenceInput
        self.configurationInput = configurationInput
    }

    func validate() throws {
        for input in [referenceInput, configurationInput] {
            switch input {
            case .artifact:
                break
            case .stageArtifact(let selector):
                guard let id = selector.artifactID, !id.isEmpty else {
                    throw PEXError.invalidInput("Native PEX inputs require an exact stage artifact ID")
                }
            case .path, .stageRawArtifact:
                throw PEXError.invalidInput("Native PEX reference and configuration require digest-bound artifacts")
            }
        }
    }

    func capture(context: FlowExecutionContext, stageID: String) async throws
        -> (reference: PEXNativeInputReference, artifacts: [FlowArtifactBinding], consumedReferences: [ArtifactReference]) {
        try validate()
        let root = try context.xcircuiteProjectRoot()
        let runDirectory = try context.xcircuiteRunDirectory()
        let document = try await referenceInput.resolveArtifactReference(
            projectRoot: root, runDirectory: runDirectory, infrastructure: context.infrastructure,
            artifactID: "pex-native-reference-input", kind: .other, format: .json
        )
        let url = try document.localLocator().location.resolvedFileURL(relativeTo: root)
        let data = try PEXBoundedInputReader().read(url, maximumBytes: 4 * 1024 * 1024)
        try PEXNativeFlowInputCapture.requireIdentity(data, expected: document.reference.id)
        let reference: PEXNativeInputReference
        do {
            reference = try JSONDecoder().decode(PEXNativeInputReference.self, from: data)
        } catch let error as PEXError {
            throw error
        } catch {
            throw PEXError.invalidInput("Invalid typed native PEX reference document: \(error)")
        }
        let configuration = try await configurationInput.resolveArtifactReference(
            projectRoot: root, runDirectory: runDirectory, infrastructure: context.infrastructure,
            artifactID: "pex-native-configuration-input",
            kind: try ArtifactKind(rawValue: PEXArtifactKind.nativeConfigurationInput.foundationRawValue), format: .json
        )
        let configurationURL = try configuration.localLocator().location.resolvedFileURL(relativeTo: root)
        guard configurationURL.standardizedFileURL == reference.configurationURL.standardizedFileURL else {
            throw PEXError.invalidInput("Native PEX configuration location does not match its explicit artifact binding")
        }
        let retainedDocument = try await context.persistArtifact(
            data, artifactID: "pex-native-reference-input", stageID: stageID, directory: "inputs",
            fileName: "native-reference.json", role: .input, kind: .other, format: .json, mode: .immutable
        )
        let captured = try await PEXNativeFlowInputCapture.capture(
            reference, configurationBinding: configuration, context: context, stageID: stageID
        )
        return (captured.reference, [retainedDocument] + captured.artifacts, [document.reference] + captured.consumedReferences)
    }
}
