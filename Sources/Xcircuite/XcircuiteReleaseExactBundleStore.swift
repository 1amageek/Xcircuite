import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation
import ReleaseCore

/// Retains an already validated exact ReleaseEngine bundle in the workspace
/// lineage without assuming release-policy ownership.
public struct XcircuiteReleaseExactBundleStore: Sendable {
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
        _ bundle: ReleaseExactBundle,
        runID: String
    ) async throws(XcircuiteReleaseExactBundleStoreError)
        -> FlowArtifactBinding {
        guard !runID.isEmpty else {
            throw .invalidRunID
        }
        do {
            try DefaultReleaseExactBundleValidator().validate(bundle)
        } catch let error {
            throw .invalidBundle(error)
        }

        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let content = try encoder.encode(bundle)
            let digest = try digester.digest(data: content, using: .sha256)
            let descriptor = ArtifactDescriptor(
                role: .output,
                kind: .release,
                format: .json
            )
            let reference = try ArtifactReference(
                digest: digest,
                byteCount: UInt64(content.count),
                descriptor: descriptor
            )
            let sourceLedger = try await workspaceStore.loadRunLedger(
                runID: runID
            )
            let contentIdentities = Set(bundle.contentIdentities)
            var seenInputs = Set<ArtifactReference>()
            let retainedInputs: [ArtifactReference] = sourceLedger.artifacts.compactMap { artifact in
                guard contentIdentities.contains(artifact.reference.id),
                      seenInputs.insert(artifact.reference).inserted else {
                    return nil
                }
                return artifact.reference
            }
            let logicalID = "release-exact-bundle-\(digest.hexadecimalValue)"
            let action = FlowRunActionRecord(
                actionID: logicalID,
                runID: runID,
                actor: FlowRunActor(
                    kind: .system,
                    identifier: "ReleaseEngine"
                ),
                actionKind: "release.retainExactBundle",
                status: .succeeded,
                inputs: retainedInputs,
                outputs: [reference],
                createdAt: sourceLedger.runManifest.finishedAt
                    ?? sourceLedger.runManifest.createdAt
            )
            let ledger = try await workspaceStore.appendActionArtifact(
                content: content,
                logicalID: logicalID,
                relativePath: try ArtifactRelativePath(segments: [
                    XcircuiteWorkspaceLayout.directoryName,
                    "runs",
                    runID,
                    "release",
                    "exact-bundles",
                    "\(digest.hexadecimalValue).json",
                ]),
                descriptor: descriptor,
                producer: try ProducerIdentity(
                    kind: .library,
                    identifier: "ReleaseEngine",
                    version: "1"
                ),
                action: action
            )
            guard let binding = ledger.artifacts.first(where: {
                $0.logicalID == logicalID && $0.reference == reference
            }) else {
                throw XcircuiteReleaseExactBundleStoreError.persistenceFailed(
                    "The exact release bundle action did not retain its output artifact."
                )
            }
            return binding
        } catch {
            if let error = error as? XcircuiteReleaseExactBundleStoreError {
                throw error
            }
            throw .persistenceFailed(String(describing: error))
        }
    }
}
