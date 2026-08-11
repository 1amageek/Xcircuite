public struct XcircuiteVerificationRequirement: Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable, Hashable {
        case flowStage
        case review
        case approval
        case qualification
        case retention
    }

    public let requirementID: String
    public let kind: Kind
    public let stageID: String?
    public let requiredEvidenceType: String
    public let canonicalResultLogicalID: String?
    public let attestationLogicalID: String?

    public init(
        requirementID: String,
        kind: Kind,
        stageID: String? = nil,
        requiredEvidenceType: String,
        canonicalResultLogicalID: String? = nil,
        attestationLogicalID: String? = nil
    ) {
        self.requirementID = requirementID
        self.kind = kind
        self.stageID = stageID
        self.requiredEvidenceType = requiredEvidenceType
        self.canonicalResultLogicalID = canonicalResultLogicalID
        self.attestationLogicalID = attestationLogicalID
    }
}
