import DesignFlowKernel

/// The exact inputs of one parameter sweep.
public struct XcircuiteParameterSweepRequest: Sendable, Hashable {
    /// The run that owns the sweep record. Each evaluated point gets a child run.
    public let runID: String
    public let definition: XcircuiteParameterSweepDefinition
    /// The retained netlist from which the base revision was imported.
    public let sourceNetlistArtifact: FlowArtifactBinding
    /// The exact base revision and the budget that applies to each point.
    public let editScope: XcircuiteDesignEditScope
    /// The verification executors that every point must pass.
    public let runtimeSpec: XcircuiteFlowRuntimeSpec
    public let workspaceID: FlowWorkspaceID
    public let maximumVerificationArtifactByteCount: UInt64

    public init(
        runID: String,
        definition: XcircuiteParameterSweepDefinition,
        sourceNetlistArtifact: FlowArtifactBinding,
        editScope: XcircuiteDesignEditScope,
        runtimeSpec: XcircuiteFlowRuntimeSpec,
        workspaceID: FlowWorkspaceID,
        maximumVerificationArtifactByteCount: UInt64 = 16 * 1_024 * 1_024
    ) {
        self.runID = runID
        self.definition = definition
        self.sourceNetlistArtifact = sourceNetlistArtifact
        self.editScope = editScope
        self.runtimeSpec = runtimeSpec
        self.workspaceID = workspaceID
        self.maximumVerificationArtifactByteCount = maximumVerificationArtifactByteCount
    }
}
