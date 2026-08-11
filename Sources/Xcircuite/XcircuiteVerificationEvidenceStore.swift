import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation

/// Persists the exact candidate evidence produced by the common verification
/// dispatcher without taking ownership of flow execution.
public struct XcircuiteVerificationEvidenceStore: Sendable {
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
        _ evidence: FlowCandidateEvidenceBinding,
        commitExecutionArtifact: FlowArtifactBinding
    ) async throws(XcircuiteVerificationEvidenceStoreError)
        -> FlowArtifactBinding {
        guard evidence.commitReceipt == commitExecutionArtifact.reference else {
            throw .invalidEvidence(
                "The verification evidence names another commit execution artifact."
            )
        }
        do {
            try FlowCandidateEvidenceBindingValidator().validate(
                evidence,
                requiredStageIDs: Set(evidence.stageEvidence.map(\.stageID))
            )
        } catch {
            throw .invalidEvidence(String(describing: error))
        }

        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let content = try encoder.encode(evidence)
            let digest = try digester.digest(data: content, using: .sha256)
            let logicalID = "candidate-verification-evidence-\(digest.hexadecimalValue)"
            let descriptor = ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            )
            let reference = try ArtifactReference(
                digest: digest,
                byteCount: UInt64(content.count),
                descriptor: descriptor
            )
            var seenInputs = Set<ArtifactReference>()
            let actionInputs = ([evidence.commitReceipt] + evidence.stageEvidence.flatMap {
                [$0.result] + $0.rawEvidence
            }).filter {
                seenInputs.insert($0).inserted
            }
            let sourceLedger = try await workspaceStore.loadRunLedger(
                runID: evidence.runID
            )
            let action = FlowRunActionRecord(
                actionID: "verification-evidence-\(digest.hexadecimalValue)",
                runID: evidence.runID,
                actor: FlowRunActor(
                    kind: .system,
                    identifier: "XcircuiteVerificationDispatcher"
                ),
                actionKind: "verification.bindCandidateEvidence",
                status: .succeeded,
                inputs: actionInputs,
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
                    evidence.runID,
                    "reports",
                    "\(digest.hexadecimalValue).json",
                ]),
                descriptor: descriptor,
                producer: try ProducerIdentity(
                    kind: .library,
                    identifier: "XcircuiteVerificationDispatcher",
                    version: "1"
                ),
                action: action
            )
            guard let binding = ledger.artifacts.first(where: {
                $0.logicalID == logicalID && $0.reference == reference
            }) else {
                throw XcircuiteVerificationEvidenceStoreError.persistenceFailed(
                    "The verification evidence action did not retain its output artifact."
                )
            }
            return binding
        } catch {
            if let error = error as? XcircuiteVerificationEvidenceStoreError {
                throw error
            }
            throw .persistenceFailed(String(describing: error))
        }
    }
}
