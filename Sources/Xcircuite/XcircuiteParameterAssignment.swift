import Foundation

public struct XcircuiteParameterAssignment: Codable, Sendable, Hashable {
    public var name: String
    public var value: Double
    public var unit: String?
    public var target: XcircuiteCircuitParameterTarget?

    public init(
        name: String,
        value: Double,
        unit: String? = nil,
        target: XcircuiteCircuitParameterTarget? = nil
    ) {
        self.name = name
        self.value = value
        self.unit = unit
        self.target = target
    }
}
