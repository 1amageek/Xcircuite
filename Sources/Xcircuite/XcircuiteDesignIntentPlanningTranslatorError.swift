public enum XcircuiteDesignIntentPlanningTranslatorError:
    Error,
    Sendable,
    Equatable
{
    case missingExactIntentArtifact
    case unsupportedSchemaVersion(Int)
    case emptyIntentID
    case emptyObjectives
    case emptyVerificationGates
    case invalidIdentifier(field: String, value: String)
    case duplicateReference(String)
    case reservedReference(String)
    case referenceMissingArtifactIdentity(String)
    case duplicateAssumption(String)
    case duplicateRisk(String)
    case duplicateObjective(String)
    case duplicateConstraint(String)
    case duplicateVerificationGate(String)
    case unknownSourceReference(ownerID: String, referenceID: String)
    case unknownObjectiveReference(riskID: String, objectiveID: String)
    case riskContainsExecutableAction(String)
}
