import CircuitDesignDatabaseSchema
import DesignFlowKernel

/// A circuit candidate produced from exact parameter assignments.
public struct XcircuiteCircuitCandidate: Sendable, Hashable {
    public let state: CircuitDatabaseState
    /// The complete netlist with the assigned values.
    public let netlistArtifact: FlowArtifactBinding
    /// The structural netlist of the LVS top cell.
    public let lvsSchematicNetlistArtifact: FlowArtifactBinding
    public let lvsSchematicProjectionArtifact: FlowArtifactBinding
    public let lvsTopCell: String
    public let designChange: XcircuiteDesignChange
    public let designChangeArtifact: FlowArtifactBinding
    public let mutationExecution: XcircuiteCandidateMutationExecution
    public let mutationArtifacts: XcircuiteCandidateMutationExecutionArtifacts

    public init(
        state: CircuitDatabaseState,
        netlistArtifact: FlowArtifactBinding,
        lvsSchematicNetlistArtifact: FlowArtifactBinding,
        lvsSchematicProjectionArtifact: FlowArtifactBinding,
        lvsTopCell: String,
        designChange: XcircuiteDesignChange,
        designChangeArtifact: FlowArtifactBinding,
        mutationExecution: XcircuiteCandidateMutationExecution,
        mutationArtifacts: XcircuiteCandidateMutationExecutionArtifacts
    ) {
        self.state = state
        self.netlistArtifact = netlistArtifact
        self.lvsSchematicNetlistArtifact = lvsSchematicNetlistArtifact
        self.lvsSchematicProjectionArtifact = lvsSchematicProjectionArtifact
        self.lvsTopCell = lvsTopCell
        self.designChange = designChange
        self.designChangeArtifact = designChangeArtifact
        self.mutationExecution = mutationExecution
        self.mutationArtifacts = mutationArtifacts
    }
}
