public enum XcircuiteDesignEditScopeError: Error, Sendable, Hashable {
    case zeroPayloadByteBudget
    case zeroPrimitiveMutationBudget
    case zeroValidationWorkUnitBudget
    case baseRevisionDatabaseMismatch
}
