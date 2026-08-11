import DesignFlowKernel

/// The exact promotion record and its immutable workspace artifact binding.
public struct XcircuiteCandidatePromotionExecution: Sendable, Hashable, Codable {
    public let record: XcircuiteCandidatePromotionRecord
    public let artifact: FlowArtifactBinding

    public init(
        record: XcircuiteCandidatePromotionRecord,
        artifact: FlowArtifactBinding
    ) {
        self.record = record
        self.artifact = artifact
    }
}
