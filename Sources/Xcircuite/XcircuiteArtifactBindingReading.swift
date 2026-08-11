import DesignFlowKernel
import Foundation

public protocol XcircuiteArtifactBindingReading: Sendable {
    func loadArtifactContent(
        for binding: FlowArtifactBinding
    ) async throws -> Data
}
