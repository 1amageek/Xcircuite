import CircuiteFoundation
import DesignDatabaseCore

public struct XcircuiteCandidateCommitExecution: Codable, Sendable, Hashable {
    public let runID: String
    public let candidatePlanID: String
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
        candidatePlanID: String,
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
        self.candidatePlanID = candidatePlanID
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
