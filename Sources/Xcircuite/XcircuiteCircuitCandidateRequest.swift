import DesignFlowKernel

/// The exact parameter assignments to apply to one base circuit.
public struct XcircuiteCircuitCandidateRequest: Sendable, Hashable {
    /// The identifier recorded on the resulting design change.
    public let changeID: String
    public let runID: String
    public let author: FlowRunActor
    public let assignments: [XcircuiteParameterAssignment]
    public let editScope: XcircuiteDesignEditScope
    public let sourceNetlistArtifact: FlowArtifactBinding
    public let lvsTopCell: String

    public init(
        changeID: String,
        runID: String,
        author: FlowRunActor,
        assignments: [XcircuiteParameterAssignment],
        editScope: XcircuiteDesignEditScope,
        sourceNetlistArtifact: FlowArtifactBinding,
        lvsTopCell: String
    ) {
        self.changeID = changeID
        self.runID = runID
        self.author = author
        self.assignments = assignments
        self.editScope = editScope
        self.sourceNetlistArtifact = sourceNetlistArtifact
        self.lvsTopCell = lvsTopCell
    }
}
