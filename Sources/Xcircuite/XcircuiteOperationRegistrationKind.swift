public enum XcircuiteOperationRegistrationKind: String, Codable, Sendable, Hashable {
    case stage
    case mutation
    case stageThenImport
    case policy
}
