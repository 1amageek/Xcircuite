import CircuiteFoundation
import DesignDatabaseCore

public struct XcircuiteCandidateCommitExecution: Codable, Sendable, Hashable {
    public let runID: String
    public let designChangeID: String
    public let operationKey: XcircuiteOperationKey
    public let handlerVersion: String
    public let editScope: XcircuiteDesignEditScope
    public let mutationPlanDigest: ContentDigest
    public let requestDigest: ContentDigest
    public let commitResult: DesignCommitResult
    public let verificationRequirements: [XcircuiteVerificationRequirement]
    public let reconciliationCheckCount: UInt32

    public init(
        runID: String,
        designChangeID: String,
        operationKey: XcircuiteOperationKey,
        handlerVersion: String,
        editScope: XcircuiteDesignEditScope,
        mutationPlanDigest: ContentDigest,
        requestDigest: ContentDigest,
        commitResult: DesignCommitResult,
        verificationRequirements: [XcircuiteVerificationRequirement],
        reconciliationCheckCount: UInt32
    ) {
        self.runID = runID
        self.designChangeID = designChangeID
        self.operationKey = operationKey
        self.handlerVersion = handlerVersion
        self.editScope = editScope
        self.mutationPlanDigest = mutationPlanDigest
        self.requestDigest = requestDigest
        self.commitResult = commitResult
        self.verificationRequirements = verificationRequirements
        self.reconciliationCheckCount = reconciliationCheckCount
    }
}
