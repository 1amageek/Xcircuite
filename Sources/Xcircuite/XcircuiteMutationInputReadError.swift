public enum XcircuiteMutationInputReadError: Error, Sendable, Equatable {
    case payloadBudgetExceeded(actual: UInt64, maximum: UInt64)
    case payloadIdentityMismatch
}
