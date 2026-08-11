import CircuiteFoundation
import DesignFlowKernel

public protocol XcircuiteCandidateStageEvidenceExtracting: Sendable {
    var stageID: String { get }
    var evidenceType: String { get }
    var canonicalResultLogicalID: String { get }
    var attestationLogicalID: String { get }

    func extractEvidence(
        from stageResult: FlowStageResult,
        runID: String,
        candidateRevision: DesignRevisionReference,
        semanticGraphDigest: ContentDigest,
        commitReceipt: ArtifactReference,
        expectedInputArtifacts: [ArtifactReference],
        reading reader: any XcircuiteArtifactBindingReading,
        maximumArtifactByteCount: UInt64
    ) async throws(XcircuiteCandidateStageEvidenceExtractionError)
        -> FlowCandidateStageEvidence
}
