import CircuiteFoundation

public struct XcircuiteMutationRegistration: Sendable {
    public let registration: XcircuiteOperationRegistration
    public let inputSchemaID: String
    public let targetFacetIDs: Set<DesignFacetID>
    public let requiredVerification: [XcircuiteVerificationRequirement]
    public let compiler: any XcircuiteMutationPlanCompiling
    public let proposer: any XcircuiteCandidateActionProposalMaking

    public init(
        domainID: String,
        operationID: String,
        handlerVersion: String,
        handlerIdentity: String,
        inputSchemaID: String,
        targetFacetIDs: Set<DesignFacetID>,
        requiredVerification: [XcircuiteVerificationRequirement],
        compiler: any XcircuiteMutationPlanCompiling,
        proposer: any XcircuiteCandidateActionProposalMaking
    ) {
        self.registration = XcircuiteOperationRegistration(
            key: XcircuiteOperationKey(
                domainID: domainID,
                operationID: operationID
            ),
            kind: .mutation,
            handlerVersion: handlerVersion,
            handlerIdentity: handlerIdentity
        )
        self.inputSchemaID = inputSchemaID
        self.targetFacetIDs = targetFacetIDs
        self.requiredVerification = requiredVerification
        self.compiler = compiler
        self.proposer = proposer
    }
}
