import DesignFlowKernel

public protocol XcircuiteOperationReadinessEvidencePersisting: Sendable {
    func persistBehavioralEvidence(
        _ evidence: XcircuiteOperationBehavioralEvidence,
        runID: String
    ) async throws(XcircuiteOperationReadinessEvidenceStoreError)
        -> FlowArtifactBinding
}
