public enum XcircuiteExactDiagnosticSourceBindingError:
    Error,
    Sendable,
    Equatable
{
    case missingExactSummaryArtifact(source: XcircuitePlanningProblemSource)
    case summaryReferenceMissing(refID: String)
    case duplicateSummaryReference(refID: String, count: Int)
}
