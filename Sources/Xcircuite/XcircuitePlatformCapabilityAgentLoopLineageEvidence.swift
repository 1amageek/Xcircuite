import DesignFlowKernel

public struct XcircuitePlatformCapabilityAgentLoopLineageEvidence:
    Codable, Sendable, Hashable
{
    public let lineageID: String
    public let runID: String
    public let operationKey: XcircuiteOperationKey
    public let handlerVersion: String
    public let lineageArtifact: FlowArtifactBinding
    public let verifiedArtifactIdentityCount: Int
    public let qualificationState: XcircuiteAgentLoopLineageQualificationState

    public init(
        lineageID: String,
        runID: String,
        operationKey: XcircuiteOperationKey,
        handlerVersion: String,
        lineageArtifact: FlowArtifactBinding,
        verifiedArtifactIdentityCount: Int,
        qualificationState: XcircuiteAgentLoopLineageQualificationState
    ) {
        self.lineageID = lineageID
        self.runID = runID
        self.operationKey = operationKey
        self.handlerVersion = handlerVersion
        self.lineageArtifact = lineageArtifact
        self.verifiedArtifactIdentityCount = verifiedArtifactIdentityCount
        self.qualificationState = qualificationState
    }
}
