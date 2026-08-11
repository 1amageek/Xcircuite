public enum XcircuiteNormalizedDiagnosticPlanningTranslatorError:
    Error,
    Sendable,
    Equatable
{
    case missingExactSummaryArtifact
    case unsupportedSchemaVersion(Int)
    case familyMismatch(expected: String, actual: String)
    case emptyDiagnostics
    case duplicateDiagnosticID(String)
    case invalidIdentifier(field: String, value: String)
    case unsupportedDiagnosticKind(
        family: String,
        diagnosticID: String,
        kind: String
    )
    case invalidDiagnosticSeverity(diagnosticID: String, severity: String)
    case duplicateInputReference(String)
    case reservedInputReference(String)
    case inputReferenceMissingArtifactIdentity(String)
    case duplicateDiagnosticInputReference(
        diagnosticID: String,
        referenceID: String
    )
    case unknownInputReference(diagnosticID: String, referenceID: String)
    case duplicateConstraintID(String)
    case emptyVerificationGates
    case duplicateVerificationGate(String)
}
