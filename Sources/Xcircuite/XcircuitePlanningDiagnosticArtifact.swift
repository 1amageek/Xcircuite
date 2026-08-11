public struct XcircuitePlanningDiagnosticArtifact: Codable, Sendable, Hashable {
    public static let currentSchemaVersion = 1

    public struct Diagnostic: Codable, Sendable, Hashable {
        public let diagnosticID: String
        public let kind: String
        public let code: String
        public let severity: String
        public let summary: String
        public let objectiveKind: String
        public let target: String
        public let sourceObjectIDs: [String]
        public let inputReferenceIDs: [String]
        public let currentValue: PlanningParameterValue?
        public let requiredValue: PlanningParameterValue?
        public let unit: String?
        public let constraints: [Constraint]

        public init(
            diagnosticID: String,
            kind: String,
            code: String,
            severity: String,
            summary: String,
            objectiveKind: String,
            target: String,
            sourceObjectIDs: [String] = [],
            inputReferenceIDs: [String] = [],
            currentValue: PlanningParameterValue? = nil,
            requiredValue: PlanningParameterValue? = nil,
            unit: String? = nil,
            constraints: [Constraint] = []
        ) {
            self.diagnosticID = diagnosticID
            self.kind = kind
            self.code = code
            self.severity = severity
            self.summary = summary
            self.objectiveKind = objectiveKind
            self.target = target
            self.sourceObjectIDs = sourceObjectIDs
            self.inputReferenceIDs = inputReferenceIDs
            self.currentValue = currentValue
            self.requiredValue = requiredValue
            self.unit = unit
            self.constraints = constraints
        }
    }

    public struct Constraint: Codable, Sendable, Hashable {
        public let constraintID: String
        public let kind: String
        public let severity: String
        public let description: String

        public init(
            constraintID: String,
            kind: String,
            severity: String,
            description: String
        ) {
            self.constraintID = constraintID
            self.kind = kind
            self.severity = severity
            self.description = description
        }
    }

    public let schemaVersion: Int
    public let family: String
    public let diagnostics: [Diagnostic]
    public let candidateInputReferences: [XcircuitePlanningReference]
    public let verificationGates: [XcircuitePlanningVerificationGate]

    public init(
        family: String,
        diagnostics: [Diagnostic],
        candidateInputReferences: [XcircuitePlanningReference] = [],
        verificationGates: [XcircuitePlanningVerificationGate]
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.family = family
        self.diagnostics = diagnostics
        self.candidateInputReferences = candidateInputReferences
        self.verificationGates = verificationGates
    }
}
