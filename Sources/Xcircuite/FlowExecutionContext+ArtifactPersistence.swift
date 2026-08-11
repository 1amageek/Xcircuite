import CircuiteFoundation
import DesignFlowKernel
import Foundation

extension FlowExecutionContext {
    func persistArtifactEnvelope(
        _ envelope: FlowArtifactEnvelope,
        producer: ProducerIdentity? = nil
    ) async throws -> FlowArtifactBinding {
        try FlowArtifactEnvelopeValidator().validate(envelope)
        let integrity = await infrastructure.verifyArtifact(envelope.binding)
        guard integrity.isVerified else {
            throw FlowArtifactEnvelopeValidationError.referenceIntegrityFailed(
                path: envelope.binding.availabilityDescription,
                message: integrity.issues.map { $0.code.rawValue }.joined(separator: ", ")
            )
        }
        guard let stageID = envelope.stageID,
              !stageID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw FlowArtifactEnvelopeValidationError.emptyField("stageID")
        }
        try FlowIdentifierValidator().validate(stageID, kind: .stageID)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let logicalID = "\(stageID)-\(envelope.artifactID)-envelope"
        let relativePath = try artifactRelativePath(
            ".xcircuite/runs/\(runID)/evidence/\(stageID)/\(stageID)-\(envelope.artifactID)-envelope.json"
        )
        return try await infrastructure.persistArtifact(
            content: encoder.encode(envelope),
            logicalID: logicalID,
            relativePath: relativePath,
            descriptor: ArtifactDescriptor(role: .output, kind: .report, format: .json),
            runID: runID,
            producer: producer,
            mode: .replaceable
        )
    }

    func persistJSONArtifact<Value: Encodable>(
        _ value: Value,
        artifactID: String,
        stageID: String,
        directory: String = "raw",
        fileName: String,
        role: ArtifactRole = .output,
        kind: ArtifactKind = .report,
        producer: ProducerIdentity? = nil,
        mode: FlowArtifactPersistenceMode = .replaceable
    ) async throws -> FlowArtifactBinding {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try await persistArtifact(
            encoder.encode(value),
            artifactID: artifactID,
            stageID: stageID,
            directory: directory,
            fileName: fileName,
            role: role,
            kind: kind,
            format: .json,
            producer: producer,
            mode: mode
        )
    }

    func persistArtifact(
        _ content: Data,
        artifactID: String,
        stageID: String,
        directory: String = "raw",
        fileName: String,
        role: ArtifactRole = .output,
        kind: ArtifactKind,
        format: ArtifactFormat,
        producer: ProducerIdentity? = nil,
        mode: FlowArtifactPersistenceMode = .replaceable
    ) async throws -> FlowArtifactBinding {
        return try await infrastructure.persistArtifact(
            content: content,
            logicalID: artifactID,
            relativePath: artifactRelativePath(
                ".xcircuite/runs/\(runID)/stages/\(stageID)/\(directory)/\(fileName)"
            ),
            descriptor: ArtifactDescriptor(role: role, kind: kind, format: format),
            runID: runID,
            producer: producer,
            mode: mode
        )
    }

    private func artifactRelativePath(_ path: String) throws -> ArtifactRelativePath {
        try ArtifactRelativePath(
            segments: path.split(
                separator: "/",
                omittingEmptySubsequences: false
            ).map(String.init)
        )
    }
}
