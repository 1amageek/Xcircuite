import DesignFlowKernel

public struct XcircuiteOperationBlocker: Codable, Sendable, Hashable {
    public let operationKey: XcircuiteOperationKey
    public let reasonCode: String
    public let evidenceArtifacts: [FlowArtifactBinding]

    public init(
        operationKey: XcircuiteOperationKey,
        reasonCode: String,
        evidenceArtifacts: [FlowArtifactBinding] = []
    ) {
        self.operationKey = operationKey
        self.reasonCode = reasonCode
        self.evidenceArtifacts = evidenceArtifacts
    }
}
