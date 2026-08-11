import DesignFlowKernel

public struct XcircuiteSymbolicPlannerInstalledSolverLaneDiscoveryResult: Codable, Sendable, Hashable {
    public var lane: XcircuiteSymbolicPlannerInstalledSolverLane
    public var laneArtifact: FlowArtifactBinding

    public init(
        lane: XcircuiteSymbolicPlannerInstalledSolverLane,
        laneArtifact: FlowArtifactBinding
    ) {
        self.lane = lane
        self.laneArtifact = laneArtifact
    }
}
