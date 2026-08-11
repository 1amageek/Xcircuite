public struct XcircuiteDesignIntentArtifact: Codable, Sendable, Hashable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let intentID: String
    public let sourceReferences: [XcircuitePlanningReference]
    public let initialStateReferences: [XcircuitePlanningReference]
    public let assumptions: [XcircuitePlanningAssumption]
    public let riskClassifications: [XcircuitePlanningRiskClassification]
    public let objectives: [XcircuitePlanningObjective]
    public let constraints: [XcircuitePlanningConstraint]
    public let costModel: XcircuitePlanningCostModel
    public let verificationGates: [XcircuitePlanningVerificationGate]
    public let resumeContract: XcircuitePlanningResumeContract

    public init(
        intentID: String,
        sourceReferences: [XcircuitePlanningReference],
        initialStateReferences: [XcircuitePlanningReference],
        assumptions: [XcircuitePlanningAssumption] = [],
        riskClassifications: [XcircuitePlanningRiskClassification] = [],
        objectives: [XcircuitePlanningObjective],
        constraints: [XcircuitePlanningConstraint],
        costModel: XcircuitePlanningCostModel,
        verificationGates: [XcircuitePlanningVerificationGate],
        resumeContract: XcircuitePlanningResumeContract
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.intentID = intentID
        self.sourceReferences = sourceReferences
        self.initialStateReferences = initialStateReferences
        self.assumptions = assumptions
        self.riskClassifications = riskClassifications
        self.objectives = objectives
        self.constraints = constraints
        self.costModel = costModel
        self.verificationGates = verificationGates
        self.resumeContract = resumeContract
    }
}
