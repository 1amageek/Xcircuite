public struct XcircuiteOperationRegistration: Codable, Sendable, Hashable {
    public let key: XcircuiteOperationKey
    public let kind: XcircuiteOperationRegistrationKind
    public let handlerVersion: String
    public let handlerIdentity: String

    public init(
        key: XcircuiteOperationKey,
        kind: XcircuiteOperationRegistrationKind,
        handlerVersion: String,
        handlerIdentity: String
    ) {
        self.key = key
        self.kind = kind
        self.handlerVersion = handlerVersion
        self.handlerIdentity = handlerIdentity
    }
}
