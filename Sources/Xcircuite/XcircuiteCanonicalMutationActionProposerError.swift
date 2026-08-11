public enum XcircuiteCanonicalMutationActionProposerError:
    Error,
    Sendable,
    Equatable
{
    case operationMismatch(
        expected: XcircuiteOperationKey,
        actual: XcircuiteOperationKey
    )
}
