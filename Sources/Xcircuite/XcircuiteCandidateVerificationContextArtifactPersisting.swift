import CircuiteFoundation
import DesignFlowKernel
import Foundation

public protocol XcircuiteCandidateVerificationContextArtifactPersisting: Sendable {
    func persistProjectArtifact(
        content: Data,
        logicalID: String,
        relativePath: ArtifactRelativePath,
        descriptor: ArtifactDescriptor,
        producer: ProducerIdentity?,
        mode: FlowArtifactPersistenceMode
    ) async throws -> FlowArtifactBinding
}

extension XcircuiteWorkspaceStore:
    XcircuiteCandidateVerificationContextArtifactPersisting {}
