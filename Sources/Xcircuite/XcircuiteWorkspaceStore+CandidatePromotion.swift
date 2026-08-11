import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation

extension XcircuiteWorkspaceStore: XcircuiteCandidatePromotionLedgerPersisting {
    public func persistCandidatePromotion(
        _ record: XcircuiteCandidatePromotionRecord
    ) async throws -> FlowArtifactBinding {
        guard !record.runID.isEmpty else {
            throw XcircuiteWorkspaceStoreError.encodeFailed(
                "Candidate promotion run identity is empty."
            )
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let content = try encoder.encode(record)
        let digest = try SHA256ContentDigester().digest(
            data: content,
            using: .sha256
        )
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
        let authorizationContent = try encoder.encode(record.authorization)
        let authorizationReference = try ArtifactReference(
            digest: SHA256ContentDigester().digest(
                data: authorizationContent,
                using: .sha256
            ),
            byteCount: UInt64(authorizationContent.count),
            descriptor: descriptor
        )
        let logicalID = "candidate-promotion-record-\(digest.hexadecimalValue)"
        let action = FlowRunActionRecord(
            actionID: logicalID,
            runID: record.runID,
            actor: FlowRunActor(
                kind: .system,
                identifier: "XcircuiteCandidatePromotionExecutor"
            ),
            actionKind: "candidate.promotion.referenceCAS",
            status: .succeeded,
            inputs: [authorizationReference],
            outputs: [reference],
            createdAt: record.recordedAt
        )
        let ledger = try await appendActionArtifact(
            content: content,
            logicalID: logicalID,
            relativePath: try ArtifactRelativePath(segments: [
                XcircuiteWorkspaceLayout.directoryName,
                "runs",
                record.runID,
                "actions",
                "database-candidates",
                "promotions",
                "\(digest.hexadecimalValue).json",
            ]),
            descriptor: descriptor,
            producer: try ProducerIdentity(
                kind: .library,
                identifier: "XcircuiteCandidatePromotionExecutor",
                version: "1"
            ),
            action: action
        )
        guard let binding = ledger.artifacts.first(where: {
            $0.logicalID == logicalID && $0.reference == reference
        }) else {
            throw XcircuiteWorkspaceStoreError.encodeFailed(
                "The candidate promotion action did not retain its output artifact."
            )
        }
        return binding
    }
}
