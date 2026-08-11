import DesignFlowKernel
import Foundation

public struct XcircuiteOperationProductionQualificationRequest:
    Codable,
    Sendable,
    Hashable
{
    public let operationKey: XcircuiteOperationKey
    public let recordArtifact: FlowArtifactBinding
    public let supportingArtifacts: [FlowArtifactBinding]
    public let expectedToolID: String
    public let evaluatedAt: Date

    public init(
        operationKey: XcircuiteOperationKey,
        recordArtifact: FlowArtifactBinding,
        supportingArtifacts: [FlowArtifactBinding],
        expectedToolID: String,
        evaluatedAt: Date
    ) {
        self.operationKey = operationKey
        self.recordArtifact = recordArtifact
        self.supportingArtifacts = supportingArtifacts
        self.expectedToolID = expectedToolID
        self.evaluatedAt = evaluatedAt
    }
}
