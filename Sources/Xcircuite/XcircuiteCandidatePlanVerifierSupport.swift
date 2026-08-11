import CircuiteFoundation
import DesignFlowKernel

struct ActionDomainSnapshotContext: Sendable, Hashable {
    var snapshot: XcircuitePlanningActionDomainSnapshot
    var reference: FlowArtifactBinding
}

struct SymbolicVerificationSummary: Sendable, Hashable {
    var stepResults: [XcircuitePlanVerificationStepResult]
    var initialSymbolicState: [String]
    var finalSymbolicState: [String]
}

func uniqueArtifactReferences(
    _ references: [ArtifactReference]
) -> [ArtifactReference] {
    var seen: Set<ArtifactID> = []
    return references.filter { seen.insert($0.id).inserted }
}

func uniqueArtifactBindings(
    _ bindings: [FlowArtifactBinding]
) -> [FlowArtifactBinding] {
    var seen = Set<FlowArtifactBinding>()
    return bindings.filter { seen.insert($0).inserted }
}
