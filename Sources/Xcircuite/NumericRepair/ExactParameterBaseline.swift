import CircuitDesignDatabaseSchema

/// A selection filter for one validated, source-bound revision.
/// Unknown or malformed assignments must reach the domain patch validator.
struct ExactParameterBaseline {
    private let values: [XcircuiteCircuitParameterTarget: CircuitDatabaseParameterValue]

    init(_ state: CircuitDatabaseState) {
        var index: [XcircuiteCircuitParameterTarget: CircuitDatabaseParameterValue] = [:]
        for instance in state.instances {
            for parameter in instance.parameters {
                let target = XcircuiteCircuitParameterTarget(
                    instanceName: instance.name, parameterName: parameter.name
                )
                index[target] = parameter.value
            }
        }
        values = index
    }

    func matches(_ assignments: [XcircuiteParameterAssignment]) -> Bool {
        guard !assignments.isEmpty else { return false }
        var seen = Set<XcircuiteCircuitParameterTarget>()
        for assignment in assignments {
            guard let target = assignment.target, seen.insert(target).inserted else {
                return false
            }
            switch values[target] {
            case .real(let value):
                guard value == assignment.value else { return false }
            case .integer(let value):
                guard Int64(exactly: assignment.value) == value else { return false }
            default:
                return false
            }
        }
        return true
    }
}
