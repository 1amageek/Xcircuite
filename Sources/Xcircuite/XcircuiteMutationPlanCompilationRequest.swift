import CircuiteFoundation
import DesignFlowKernel

public struct XcircuiteMutationPlanCompilationRequest: Sendable, Hashable {
    public let editScope: XcircuiteDesignEditScope
    public let sourceReferences: [XcircuitePlanningReference]
    public let mutationInputArtifact: FlowArtifactBinding
    public let designSchemaBundleDigest: ContentDigest
    public let parameterHints: [String: PlanningParameterValue]

    public init(
        editScope: XcircuiteDesignEditScope,
        sourceReferences: [XcircuitePlanningReference],
        mutationInputArtifact: FlowArtifactBinding,
        designSchemaBundleDigest: ContentDigest,
        parameterHints: [String: PlanningParameterValue]
    ) {
        self.editScope = editScope
        self.sourceReferences = sourceReferences
        self.mutationInputArtifact = mutationInputArtifact
        self.designSchemaBundleDigest = designSchemaBundleDigest
        self.parameterHints = parameterHints
    }
}
