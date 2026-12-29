import Foundation

/// Applies exact numeric values to the instance parameters of a SPICE netlist.
public protocol XcircuiteSPICENumericParameterPatching: Sendable {
    func patch(
        source: Data,
        assignments: [XcircuiteParameterAssignment],
        fileName: String?
    ) async throws(XcircuiteSPICENumericParameterPatchError)
        -> Data
}
