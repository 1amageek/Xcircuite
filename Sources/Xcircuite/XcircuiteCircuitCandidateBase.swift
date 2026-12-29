import CircuitDesignDatabaseSchema
import Foundation

/// The exact base circuit and source netlist that candidates start from.
struct XcircuiteCircuitCandidateBase: Sendable {
    let state: CircuitDatabaseState
    let netlistContent: Data
    let fileName: String?
    private let values: [XcircuiteCircuitParameterTarget: CircuitDatabaseParameterValue]

    init(state: CircuitDatabaseState, netlistContent: Data, fileName: String?) {
        self.state = state
        self.netlistContent = netlistContent
        self.fileName = fileName
        var index: [XcircuiteCircuitParameterTarget: CircuitDatabaseParameterValue] = [:]
        for instance in state.instances {
            for parameter in instance.parameters {
                index[XcircuiteCircuitParameterTarget(
                    instanceName: instance.name,
                    parameterName: parameter.name
                )] = parameter.value
            }
        }
        values = index
    }

    /// Returns whether every assignment repeats the value already in the base circuit.
    func matches(_ assignments: [XcircuiteParameterAssignment]) -> Bool {
        assignments.allSatisfy { assignment in
            switch values[assignment.target] {
            case .real(let value):
                value == assignment.value
            case .integer(let value):
                Int64(exactly: assignment.value) == value
            default:
                false
            }
        }
    }
}
