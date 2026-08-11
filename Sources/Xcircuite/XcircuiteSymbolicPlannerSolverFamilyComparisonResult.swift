import CircuiteFoundation
import DesignFlowKernel

public struct XcircuiteSymbolicPlannerSolverFamilyComparisonResult: Codable, Sendable, Hashable {
    public var comparison: XcircuiteSymbolicPlannerSolverFamilyComparison
    public var comparisonArtifact: FlowArtifactBinding

    public init(
        comparison: XcircuiteSymbolicPlannerSolverFamilyComparison,
        comparisonArtifact: FlowArtifactBinding
    ) {
        self.comparison = comparison
        self.comparisonArtifact = comparisonArtifact
    }
}
