import DesignFlowKernel
import DFTCore
import Foundation

struct FlowDFTArtifactReader: DFTArtifactReading {
    let infrastructure: any FlowRunInfrastructure

    func data(for binding: DFTArtifactBinding) async throws -> Data {
        try await infrastructure.loadArtifactContent(
            for: binding.flowArtifactBinding()
        )
    }
}
