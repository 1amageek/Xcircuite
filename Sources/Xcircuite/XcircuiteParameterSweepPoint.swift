/// One point that the author of a sweep asks Xcircuite to evaluate.
public struct XcircuiteParameterSweepPoint: Codable, Sendable, Hashable {
    /// The identifier chosen by the author, unique within the sweep.
    public let pointID: String
    /// The values applied together to the base circuit.
    public let assignments: [XcircuiteParameterAssignment]

    public init(pointID: String, assignments: [XcircuiteParameterAssignment]) {
        self.pointID = pointID
        self.assignments = assignments
    }
}
