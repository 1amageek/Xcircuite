import DesignFlowKernel

public protocol XcircuiteAgentLoopLineageArtifactReading:
    XcircuiteArtifactBindingReading {
    func loadRunManifest(runID: String) async throws -> FlowRunManifest
}

extension XcircuiteWorkspaceStore: XcircuiteAgentLoopLineageArtifactReading {}
