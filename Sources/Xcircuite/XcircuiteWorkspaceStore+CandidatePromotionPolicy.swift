import DesignFlowKernel

/// Exposes verified workspace artifact reads to DesignFlowKernel policy without
/// moving promotion authority or database CAS ownership into the workspace.
extension XcircuiteWorkspaceStore: FlowCandidatePromotionArtifactReading {}
