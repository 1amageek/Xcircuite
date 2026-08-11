import DesignFlowKernel

public protocol XcircuiteCandidatePromotionLedgerPersisting: Sendable {
    func persistCandidatePromotion(
        _ record: XcircuiteCandidatePromotionRecord
    ) async throws -> FlowArtifactBinding
}
