import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation

/// Admits design changes and retains the admitted bytes as immutable artifacts.
public struct XcircuiteDesignChangeArtifactStore:
    XcircuiteDesignChangePersisting,
    Sendable
{
    private let workspaceStore: XcircuiteWorkspaceStore
    private let operationRegistry: XcircuiteOperationRegistry
    private let digester: any ContentDigesting

    public init(
        workspaceStore: XcircuiteWorkspaceStore,
        operationRegistry: XcircuiteOperationRegistry,
        digester: any ContentDigesting = SHA256ContentDigester()
    ) {
        self.workspaceStore = workspaceStore
        self.operationRegistry = operationRegistry
        self.digester = digester
    }

    /// Admits a document exactly as its author wrote it and retains those bytes.
    ///
    /// - Parameters:
    ///   - content: The UTF-8 JSON written by the author.
    ///   - runID: The run that the change must name.
    public func admit(
        _ content: Data,
        runID: String
    ) async throws(XcircuiteDesignChangeArtifactStoreError)
        -> (change: XcircuiteDesignChange, artifact: FlowArtifactBinding) {
        let change: XcircuiteDesignChange
        do {
            change = try XcircuiteAuthoredJSONDecoder().decode(
                XcircuiteDesignChange.self,
                from: content
            )
        } catch let error {
            throw .invalidDocument(error)
        }
        guard change.runID == runID else {
            throw .runMismatch(expected: runID, actual: change.runID)
        }
        try await validate(change)
        return (change, try await retain(content, runID: runID))
    }

    public func persist(
        _ change: XcircuiteDesignChange
    ) async throws -> FlowArtifactBinding {
        try await validate(change)
        let content: Data
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            content = try encoder.encode(change)
        } catch {
            throw XcircuiteDesignChangeArtifactStoreError
                .persistenceFailed(String(describing: error))
        }
        return try await retain(content, runID: change.runID)
    }

    /// Checks `change` against the registry and verifies every artifact it names.
    public func validate(
        _ change: XcircuiteDesignChange
    ) async throws(XcircuiteDesignChangeArtifactStoreError) {
        do {
            try XcircuiteDesignChangeValidator(
                operationRegistry: operationRegistry
            ).validate(change)
        } catch let error {
            throw .invalidChange(error)
        }
        let input = change.mutationInputArtifact
        let maximumByteCount = change.editScope.budget.maximumPayloadByteCount
        guard input.reference.byteCount <= maximumByteCount else {
            throw .mutationInputOverBudget(
                maximumByteCount: maximumByteCount,
                actualByteCount: input.reference.byteCount
            )
        }
        let manifest: FlowRunManifest
        do {
            manifest = try await workspaceStore.loadRunManifest(runID: change.runID)
        } catch {
            throw .persistenceFailed(String(describing: error))
        }
        guard manifest.artifacts.contains(input) else {
            throw .mutationInputNotRetained(
                logicalID: input.logicalID,
                runID: change.runID
            )
        }
        for artifact in [change.mutationInputArtifact] + change.basis {
            let integrity = await workspaceStore.verifyArtifact(artifact)
            guard integrity.isVerified else {
                throw .artifactUnavailable(
                    logicalID: artifact.logicalID,
                    issues: integrity.issues
                )
            }
        }
    }

    private func retain(
        _ content: Data,
        runID: String
    ) async throws(XcircuiteDesignChangeArtifactStoreError) -> FlowArtifactBinding {
        do {
            let digest = try digester.digest(data: content, using: .sha256)
            return try await workspaceStore.persistArtifact(
                content: content,
                logicalID: "design-change",
                relativePath: try ArtifactRelativePath(segments: [
                    XcircuiteWorkspaceLayout.directoryName,
                    "runs",
                    runID,
                    "design-changes",
                    "\(digest.hexadecimalValue).json",
                ]),
                descriptor: ArtifactDescriptor(
                    role: .output,
                    kind: .request,
                    format: .json
                ),
                runID: runID,
                producer: try ProducerIdentity(
                    kind: .library,
                    identifier: "XcircuiteDesignChangeArtifactStore",
                    version: "1"
                ),
                mode: .immutable
            )
        } catch {
            throw .persistenceFailed(String(describing: error))
        }
    }
}
