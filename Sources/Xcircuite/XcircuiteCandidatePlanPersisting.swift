import DesignFlowKernel

public protocol XcircuiteCandidatePlanPersisting: Sendable {
    func persist(
        _ plan: XcircuiteCandidatePlan
    ) async throws -> FlowArtifactBinding
}
