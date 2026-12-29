public enum XcircuiteDesignChangeValidationError: Error, Sendable, Hashable {
    case unsupportedSchemaVersion(Int)
    case emptyIdentity(field: String)
    case invalidDigest(field: String)
    case mutationInputExceedsBudget(actual: UInt64, maximum: UInt64)
    case duplicateVerificationRequirement(String)
    case invalidVerificationRequirement(String)
    case operationNotRegistered(XcircuiteOperationKey)
    case operationNotExecutable(XcircuiteOperationKey)
    case handlerVersionMismatch(expected: String, actual: String)
    case inputSchemaMismatch(expected: String, actual: String)
    case verificationRequirementsMismatch(missing: [String], unexpected: [String])
}
