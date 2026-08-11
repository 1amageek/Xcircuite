public struct XcircuiteCircuitParameterTarget:
    Codable,
    Sendable,
    Hashable
{
    public let instanceName: String
    public let parameterName: String

    public init(instanceName: String, parameterName: String) {
        self.instanceName = instanceName
        self.parameterName = parameterName
    }
}
