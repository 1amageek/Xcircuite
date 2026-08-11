import CircuiteFoundation
import CircuiteFoundationCrypto

public struct XcircuiteResolvedDesignEditContext: Sendable, Hashable {
    public let dependencyGraph: ResolvedDesignDependencyGraph
    public let resolutionEvidence: DesignDependencyResolutionEvidence
    public let editScope: XcircuiteDesignEditScope

    public init(
        dependencyGraph: ResolvedDesignDependencyGraph,
        resolutionEvidence: DesignDependencyResolutionEvidence,
        editScope: XcircuiteDesignEditScope
    ) throws(XcircuiteWorkspaceEditScopeError) {
        let evidenceDigest: ContentDigest
        do {
            evidenceDigest = try SHA256ContentDigester().digest(
                data: resolutionEvidence.canonicalData()
            )
        } catch {
            throw .digestFailed(String(describing: error))
        }
        guard dependencyGraph.rootRevision == editScope.baseRevision,
              dependencyGraph.dependencyRootDigest
                == editScope.dependencyRootDigest,
              dependencyGraph.semanticGraphDigest
                == editScope.semanticGraphDigest,
              resolutionEvidence.semanticGraphDigest
                == editScope.semanticGraphDigest,
              resolutionEvidence.targetMountID == editScope.targetMountID,
              evidenceDigest == editScope.resolutionEvidenceDigest else {
            throw .resolvedContextMismatch
        }
        self.dependencyGraph = dependencyGraph
        self.resolutionEvidence = resolutionEvidence
        self.editScope = editScope
    }
}
