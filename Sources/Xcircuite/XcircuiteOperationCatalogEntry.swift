/// One registered operation and everything an author needs to write a change for it.
public struct XcircuiteOperationCatalogEntry: Codable, Sendable, Hashable {
    public let registration: XcircuiteOperationRegistration
    public let readiness: XcircuiteOperationReadinessState
    /// The schema of the mutation input, or `nil` for a stage that changes no design state.
    public let inputSchemaID: String?
    /// The facets the operation may change, in ascending order.
    public let targetFacetIDs: [String]
    /// The verification a change must request.
    public let requiredVerification: [XcircuiteVerificationRequirement]
    /// The reason the operation cannot run, or `nil` when nothing blocks it.
    public let blockerReasonCode: String?

    public init(
        registration: XcircuiteOperationRegistration,
        readiness: XcircuiteOperationReadinessState,
        inputSchemaID: String?,
        targetFacetIDs: [String],
        requiredVerification: [XcircuiteVerificationRequirement],
        blockerReasonCode: String?
    ) {
        self.registration = registration
        self.readiness = readiness
        self.inputSchemaID = inputSchemaID
        self.targetFacetIDs = targetFacetIDs
        self.requiredVerification = requiredVerification
        self.blockerReasonCode = blockerReasonCode
    }
}
