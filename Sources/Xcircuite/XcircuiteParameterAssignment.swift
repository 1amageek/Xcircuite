/// One exact value for one exact instance parameter.
public struct XcircuiteParameterAssignment: Codable, Sendable, Hashable {
    /// The instance parameter that receives the value.
    public let target: XcircuiteCircuitParameterTarget
    /// The value in the base unit of the parameter.
    public let value: Double

    public init(target: XcircuiteCircuitParameterTarget, value: Double) {
        self.target = target
        self.value = value
    }
}
