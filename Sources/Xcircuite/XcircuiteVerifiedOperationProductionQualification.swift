import DesignFlowKernel
import ToolQualification

public struct XcircuiteVerifiedOperationProductionQualification:
    Sendable,
    Hashable
{
    public let operationKey: XcircuiteOperationKey
    public let handlerVersion: String
    public let handlerIdentity: String
    public let record: ToolQualificationRecord
    public let recordArtifact: FlowArtifactBinding
    public let verifiedArtifactBindings: [FlowArtifactBinding]

    init(
        operationKey: XcircuiteOperationKey,
        handlerVersion: String,
        handlerIdentity: String,
        record: ToolQualificationRecord,
        recordArtifact: FlowArtifactBinding,
        verifiedArtifactBindings: [FlowArtifactBinding]
    ) {
        self.operationKey = operationKey
        self.handlerVersion = handlerVersion
        self.handlerIdentity = handlerIdentity
        self.record = record
        self.recordArtifact = recordArtifact
        self.verifiedArtifactBindings = verifiedArtifactBindings
    }
}
