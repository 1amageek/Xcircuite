import CircuiteFoundation
import DesignFlowKernel

/// The exact inputs a registered handler compiles into one mutation plan.
public struct XcircuiteMutationPlanCompilationRequest: Sendable, Hashable {
    public let editScope: XcircuiteDesignEditScope
    public let mutationInputArtifact: FlowArtifactBinding
    /// The schema the author declared for the mutation input.
    public let inputSchemaID: String
    public let designSchemaBundleDigest: ContentDigest

    public init(
        editScope: XcircuiteDesignEditScope,
        mutationInputArtifact: FlowArtifactBinding,
        inputSchemaID: String,
        designSchemaBundleDigest: ContentDigest
    ) {
        self.editScope = editScope
        self.mutationInputArtifact = mutationInputArtifact
        self.inputSchemaID = inputSchemaID
        self.designSchemaBundleDigest = designSchemaBundleDigest
    }
}
