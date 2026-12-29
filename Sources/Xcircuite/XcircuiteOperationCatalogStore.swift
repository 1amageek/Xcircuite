import CircuiteFoundation
import DesignFlowKernel
import Foundation

/// Retains the operations that were executable when a run started.
public struct XcircuiteOperationCatalogStore: Sendable {
    /// The logical identifier of the retained catalog.
    public static let artifactID = "operation-catalog"

    private let workspaceStore: XcircuiteWorkspaceStore

    public init(workspaceStore: XcircuiteWorkspaceStore) {
        self.workspaceStore = workspaceStore
    }

    /// Stores `catalog` as an artifact of the run identified by `runID`.
    public func persist(
        _ catalog: XcircuiteOperationCatalog,
        runID: String
    ) async throws -> FlowArtifactBinding {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try await workspaceStore.persistArtifact(
            content: try encoder.encode(catalog),
            logicalID: Self.artifactID,
            relativePath: try ArtifactRelativePath(segments: [
                XcircuiteWorkspaceLayout.directoryName,
                "runs",
                runID,
                "operation-catalog.json",
            ]),
            descriptor: ArtifactDescriptor(role: .output, kind: .other, format: .json),
            runID: runID,
            producer: try ProducerIdentity(
                kind: .library,
                identifier: "XcircuiteOperationCatalogStore",
                version: "1"
            ),
            mode: .replaceable
        )
    }
}
