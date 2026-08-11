import DesignFlowKernel

public struct XcircuiteDatabaseNumericRepairLoopResult:
    Sendable,
    Hashable
{
    public let status: XcircuiteDatabaseNumericRepairLoopStatus
    public let parentRunID: String
    public let candidateSetArtifact: FlowArtifactBinding
    public let iterations: [XcircuiteDatabaseNumericRepairLoopIteration]
    public let record: XcircuiteDatabaseNumericRepairLoopRecord
    public let recordArtifact: FlowArtifactBinding

    public init(
        status: XcircuiteDatabaseNumericRepairLoopStatus,
        parentRunID: String,
        candidateSetArtifact: FlowArtifactBinding,
        iterations: [XcircuiteDatabaseNumericRepairLoopIteration],
        record: XcircuiteDatabaseNumericRepairLoopRecord,
        recordArtifact: FlowArtifactBinding
    ) {
        self.status = status
        self.parentRunID = parentRunID
        self.candidateSetArtifact = candidateSetArtifact
        self.iterations = iterations
        self.record = record
        self.recordArtifact = recordArtifact
    }
}
