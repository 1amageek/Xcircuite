import CircuiteFoundation
import DesignFlowKernel

public struct XcircuiteAgentLoopLineageVerification: Sendable, Hashable {
    public let lineage: XcircuiteAgentLoopLineage
    public let lineageArtifact: FlowArtifactBinding
    public let verifiedArtifactIdentities: Set<ArtifactID>
    public let qualificationState: XcircuiteAgentLoopLineageQualificationState

    package init(
        lineage: XcircuiteAgentLoopLineage,
        lineageArtifact: FlowArtifactBinding,
        verifiedArtifactIdentities: Set<ArtifactID>,
        qualificationState: XcircuiteAgentLoopLineageQualificationState
    ) {
        self.lineage = lineage
        self.lineageArtifact = lineageArtifact
        self.verifiedArtifactIdentities = verifiedArtifactIdentities
        self.qualificationState = qualificationState
    }
}
