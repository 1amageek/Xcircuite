import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation

/// Retains operation readiness evidence without owning verification or
/// readiness-state derivation.
public struct XcircuiteOperationReadinessEvidenceStore:
    XcircuiteOperationReadinessEvidencePersisting
{
    private let workspaceStore: XcircuiteWorkspaceStore
    private let digester: any ContentDigesting

    public init(
        workspaceStore: XcircuiteWorkspaceStore,
        digester: any ContentDigesting = SHA256ContentDigester()
    ) {
        self.workspaceStore = workspaceStore
        self.digester = digester
    }

    public func persistBehavioralEvidence(
        _ evidence: XcircuiteOperationBehavioralEvidence,
        runID: String
    ) async throws(XcircuiteOperationReadinessEvidenceStoreError)
        -> FlowArtifactBinding {
        guard !runID.isEmpty else {
            throw .invalidRunID
        }
        guard evidence.suiteID == runID else {
            throw .runIdentifierMismatch(
                expected: runID,
                actual: evidence.suiteID
            )
        }
        guard !evidence.executionEvidence.isEmpty else {
            throw .missingExecutionEvidence
        }

        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let content = try encoder.encode(evidence)
            let digest = try digester.digest(data: content, using: .sha256)
            let descriptor = ArtifactDescriptor(
                role: .output,
                kind: .evidence,
                format: .json
            )
            let reference = try ArtifactReference(
                digest: digest,
                byteCount: UInt64(content.count),
                descriptor: descriptor
            )
            var seenInputs = Set<ArtifactReference>()
            let inputs = evidence.executionEvidence.compactMap { binding in
                seenInputs.insert(binding.reference).inserted
                    ? binding.reference
                    : nil
            }
            let logicalID = "operation-behavioral-evidence-\(digest.hexadecimalValue)"
            let action = FlowRunActionRecord(
                actionID: "readiness-retain-behavioral-evidence-\(digest.hexadecimalValue)",
                runID: runID,
                actor: FlowRunActor(
                    kind: .system,
                    identifier: "XcircuiteOperationRegistry"
                ),
                actionKind: "readiness.retainBehavioralEvidence",
                status: .succeeded,
                inputs: inputs,
                outputs: [reference],
                createdAt: evidence.executedAt
            )
            let ledger = try await workspaceStore.appendActionArtifact(
                content: content,
                logicalID: logicalID,
                relativePath: try ArtifactRelativePath(segments: [
                    XcircuiteWorkspaceLayout.directoryName,
                    "runs",
                    runID,
                    "loop",
                    "readiness",
                    "behavioral-evidence",
                    "\(digest.hexadecimalValue).json",
                ]),
                descriptor: descriptor,
                producer: try ProducerIdentity(
                    kind: .library,
                    identifier: "XcircuiteOperationRegistry",
                    version: "1"
                ),
                action: action
            )
            guard let binding = ledger.artifacts.first(where: {
                $0.logicalID == logicalID && $0.reference == reference
            }) else {
                throw XcircuiteOperationReadinessEvidenceStoreError
                    .persistenceFailed(
                        "The readiness evidence action did not retain its output artifact."
                    )
            }
            return binding
        } catch {
            if let error = error as? XcircuiteOperationReadinessEvidenceStoreError {
                throw error
            }
            throw .persistenceFailed(String(describing: error))
        }
    }
}
