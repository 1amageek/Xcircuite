import Foundation

public protocol XcircuiteSPICENumericParameterPatching: Sendable {
    func patch(
        source: Data,
        assignments: [XcircuiteParameterAssignment],
        fileName: String?
    ) async throws(XcircuiteSPICENumericParameterPatchError)
        -> XcircuiteSPICENumericParameterPatchResult
}
