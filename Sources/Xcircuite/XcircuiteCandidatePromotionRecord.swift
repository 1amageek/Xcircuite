import CircuiteFoundation
import DesignDatabaseCore
import DesignFlowKernel
import Foundation

public struct XcircuiteCandidatePromotionRecord: Sendable, Hashable, Codable {
    public let runID: String
    public let authorization: FlowCandidatePromotionAuthorization
    public let operation: DesignDatabaseOperationReference
    public let requestDigest: ContentDigest
    public let initialResult: DesignReferenceUpdateResult
    public let status: DesignReferenceUpdateStatus
    public let reconciliationCheckCount: UInt32
    public let recordedAt: Date

    public init(
        runID: String,
        authorization: FlowCandidatePromotionAuthorization,
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest,
        initialResult: DesignReferenceUpdateResult,
        status: DesignReferenceUpdateStatus,
        reconciliationCheckCount: UInt32,
        recordedAt: Date
    ) {
        self.runID = runID
        self.authorization = authorization
        self.operation = operation
        self.requestDigest = requestDigest
        self.initialResult = initialResult
        self.status = status
        self.reconciliationCheckCount = reconciliationCheckCount
        self.recordedAt = recordedAt
    }
}
