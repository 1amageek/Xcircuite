import CircuiteFoundation
import DesignFlowKernel
import Foundation

extension XcircuiteWorkspaceStore {
    public func persistProjectJSON<Value: Encodable & Sendable>(
        _ value: Value,
        id: String,
        path: String,
        kind: ArtifactKind = .report,
        mode: FlowArtifactPersistenceMode = .replaceable
    ) async throws -> FlowArtifactBinding {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try await persistProjectArtifact(
            content: encoder.encode(value),
            logicalID: id,
            relativePath: try ArtifactRelativePath(
                segments: path.split(separator: "/").map(String.init)
            ),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: kind,
                format: .json
            ),
            producer: nil,
            mode: mode
        )
    }

    public func persistProjectText(
        _ value: String,
        id: String,
        path: String,
        kind: ArtifactKind = .report,
        mode: FlowArtifactPersistenceMode = .replaceable
    ) async throws -> FlowArtifactBinding {
        try await persistProjectArtifact(
            content: Data(value.utf8),
            logicalID: id,
            relativePath: try ArtifactRelativePath(
                segments: path.split(separator: "/").map(String.init)
            ),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: kind,
                format: .text
            ),
            producer: nil,
            mode: mode
        )
    }
}
