import Foundation

public protocol XcircuiteSPICEStructuralTopCellProjecting: Sendable {
    func project(
        source: Data,
        topCell: String,
        fileName: String?
    ) async throws(XcircuiteSPICEStructuralTopCellProjectionError) -> Data
}
