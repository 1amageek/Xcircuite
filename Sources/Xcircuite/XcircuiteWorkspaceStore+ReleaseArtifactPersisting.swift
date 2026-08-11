import Foundation
import ReleaseCore

extension XcircuiteWorkspaceStore: ReleaseArtifactPersisting {
    public func persist(
        _ request: ReleaseArtifactPersistenceRequest,
        relativeTo requestedProjectRoot: URL
    ) async throws -> ReleaseArtifactBinding {
        guard requestedProjectRoot.standardizedFileURL == projectRoot else {
            throw XcircuiteWorkspaceStoreError.invalidArtifactLocation(
                request.destination.materializationDescription
            )
        }
        guard request.destination.rootID == XcircuiteWorkspaceStore.workspaceArtifactRootID else {
            throw XcircuiteWorkspaceStoreError.invalidArtifactLocation(
                request.destination.materializationDescription
            )
        }
        let binding = try await persistProjectArtifact(
            content: request.bytes,
            logicalID: request.logicalID,
            relativePath: request.destination.relativePath,
            descriptor: request.destination.descriptor,
            producer: request.producer,
            mode: .createOnly
        )
        return try ReleaseArtifactBinding(
            logicalID: binding.logicalID,
            reference: binding.reference,
            availability: binding.availability
        )
    }

    public func load(
        _ artifact: ReleaseArtifactBinding,
        relativeTo requestedProjectRoot: URL
    ) async throws -> Data {
        guard requestedProjectRoot.standardizedFileURL == projectRoot else {
            throw XcircuiteWorkspaceStoreError.invalidArtifactLocation(
                artifact.materializationDescription
            )
        }
        return try await verifiedData(for: artifact)
    }
}
