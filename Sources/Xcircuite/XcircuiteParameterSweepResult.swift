import DesignFlowKernel

/// The record of a finished sweep and the artifact that retains it.
public struct XcircuiteParameterSweepResult: Codable, Sendable, Hashable {
    public let record: XcircuiteParameterSweepRecord
    public let recordArtifact: FlowArtifactBinding

    public init(record: XcircuiteParameterSweepRecord, recordArtifact: FlowArtifactBinding) {
        self.record = record
        self.recordArtifact = recordArtifact
    }
}
