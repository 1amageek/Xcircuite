import DesignFlowKernel
import Foundation

struct XcircuiteFlowInfrastructureArtifactReader: XcircuiteArtifactBindingReading {
    let infrastructure: any FlowRunInfrastructure

    func loadArtifactContent(
        for binding: FlowArtifactBinding
    ) async throws -> Data {
        try await infrastructure.loadArtifactContent(for: binding)
    }
}
