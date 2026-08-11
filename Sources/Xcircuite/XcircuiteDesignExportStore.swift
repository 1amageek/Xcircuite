import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation

public struct XcircuiteDesignExportStore: Sendable {
    private let workspaceStore: XcircuiteWorkspaceStore
    private let digester: any ContentDigesting

    public init(
        workspaceStore: XcircuiteWorkspaceStore,
        digester: any ContentDigesting = SHA256ContentDigester()
    ) {
        self.workspaceStore = workspaceStore
        self.digester = digester
    }

    public func persist(
        _ product: XcircuiteDesignExportProduct,
        runID: String
    ) async throws(XcircuiteDesignExportStoreError)
        -> XcircuiteDesignExportArtifact {
        guard !runID.isEmpty else { throw .invalidRunID }
        guard !product.content.isEmpty else { throw .emptyContent }
        do {
            let digest = try digester.digest(
                data: product.content,
                using: .sha256
            )
            let binding = try await workspaceStore.persistArtifact(
                content: product.content,
                logicalID: "database-export-\(product.exporterKey)",
                relativePath: try ArtifactRelativePath(segments: [
                    XcircuiteWorkspaceLayout.directoryName,
                    "runs",
                    runID,
                    "database-exports",
                    product.exporterKey,
                    "\(digest.hexadecimalValue).json",
                ]),
                descriptor: ArtifactDescriptor(
                    role: .output,
                    kind: .report,
                    format: .json
                ),
                runID: runID,
                producer: try ProducerIdentity(
                    kind: .library,
                    identifier: product.exporterKey,
                    version: "1"
                ),
                mode: .immutable
            )
            return XcircuiteDesignExportArtifact(
                exporterKey: product.exporterKey,
                documentSchemaID: product.documentSchemaID,
                revision: product.revision,
                state: product.state,
                artifact: binding
            )
        } catch {
            throw .persistenceFailed(String(describing: error))
        }
    }
}

public enum XcircuiteDesignExportStoreError:
    Error,
    Sendable,
    Hashable
{
    case invalidRunID
    case emptyContent
    case persistenceFailed(String)
}
