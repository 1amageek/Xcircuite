public struct XcircuiteActionDomainOperation: Codable, Sendable, Hashable {
    public var operationID: String
    public var maturity: XcircuiteOperationMaturity
    public var inputRefs: [String]
    public var preconditions: [String]
    public var effects: [String]
    public var producedArtifacts: [String]
    public var verificationGates: [String]
    public var reversible: Bool
    public var readinessState: XcircuiteOperationReadinessState
    public var registrationKind: XcircuiteOperationRegistrationKind?
    public var handlerVersion: String?
    public var handlerIdentity: String?
    public var candidateMutationExecutable: Bool

    public init(
        operationID: String,
        maturity: XcircuiteOperationMaturity,
        inputRefs: [String],
        preconditions: [String],
        effects: [String],
        producedArtifacts: [String],
        verificationGates: [String],
        reversible: Bool,
        readinessState: XcircuiteOperationReadinessState = .declared,
        registrationKind: XcircuiteOperationRegistrationKind? = nil,
        handlerVersion: String? = nil,
        handlerIdentity: String? = nil,
        candidateMutationExecutable: Bool = false
    ) {
        self.operationID = operationID
        self.maturity = maturity
        self.inputRefs = inputRefs
        self.preconditions = preconditions
        self.effects = effects
        self.producedArtifacts = producedArtifacts
        self.verificationGates = verificationGates
        self.reversible = reversible
        self.readinessState = readinessState
        self.registrationKind = registrationKind
        self.handlerVersion = handlerVersion
        self.handlerIdentity = handlerIdentity
        self.candidateMutationExecutable = candidateMutationExecutable
    }

    private enum CodingKeys: String, CodingKey {
        case operationID
        case maturity
        case inputRefs
        case preconditions
        case effects
        case producedArtifacts
        case verificationGates
        case reversible
        case readinessState
        case registrationKind
        case handlerVersion
        case handlerIdentity
        case candidateMutationExecutable
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        operationID = try container.decode(String.self, forKey: .operationID)
        maturity = try container.decode(XcircuiteOperationMaturity.self, forKey: .maturity)
        inputRefs = try container.decode([String].self, forKey: .inputRefs)
        preconditions = try container.decode([String].self, forKey: .preconditions)
        effects = try container.decode([String].self, forKey: .effects)
        producedArtifacts = try container.decode([String].self, forKey: .producedArtifacts)
        verificationGates = try container.decode([String].self, forKey: .verificationGates)
        reversible = try container.decode(Bool.self, forKey: .reversible)
        readinessState = try container.decodeIfPresent(
            XcircuiteOperationReadinessState.self,
            forKey: .readinessState
        ) ?? .declared
        registrationKind = try container.decodeIfPresent(
            XcircuiteOperationRegistrationKind.self,
            forKey: .registrationKind
        )
        handlerVersion = try container.decodeIfPresent(String.self, forKey: .handlerVersion)
        handlerIdentity = try container.decodeIfPresent(String.self, forKey: .handlerIdentity)
        candidateMutationExecutable = try container.decodeIfPresent(
            Bool.self,
            forKey: .candidateMutationExecutable
        ) ?? false
    }
}
