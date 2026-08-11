import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation

struct XcircuiteStageImportEvidenceDigest: Sendable {
    static func digest(
        for stageResult: FlowStageResult
    ) throws -> ContentDigest {
        let projection = EvidenceProjection(
            stageID: stageResult.stageID,
            status: stageResult.status,
            artifacts: stageResult.artifacts.map {
                ArtifactProjection(
                    logicalID: $0.logicalID,
                    reference: $0.reference,
                    producer: $0.producer
                )
            }.sorted {
                if $0.logicalID != $1.logicalID {
                    return $0.logicalID < $1.logicalID
                }
                return $0.reference.id.description
                    < $1.reference.id.description
            }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try SHA256ContentDigester().digest(
            data: encoder.encode(projection)
        )
    }

    private struct EvidenceProjection: Encodable {
        let stageID: String
        let status: FlowStageStatus
        let artifacts: [ArtifactProjection]
    }

    private struct ArtifactProjection: Encodable {
        let logicalID: String
        let reference: ArtifactReference
        let producer: ProducerIdentity?
    }
}
