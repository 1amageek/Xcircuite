public enum XcircuiteLogicMutationPlanCompilerError:
    Error,
    Sendable,
    Equatable
{
    case schemaMismatch(expected: String, actual: String)
    case adapterVersionMismatch(expected: String, actual: String)
    case unsupportedFacet(String)
    case baseSnapshotScopeMismatch(field: String)
}
