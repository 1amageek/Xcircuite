import DesignDatabaseCore

/// The complete database mutation result retained before verification begins.
///
/// The mutation plan remains available as lineage evidence instead of being
/// reduced to the digest carried by the commit execution.
public struct XcircuiteCandidateMutationExecution: Codable, Sendable, Hashable {
    public let mutationPlan: DesignMutationPlan
    public let commitExecution: XcircuiteCandidateCommitExecution
    public let revisionDiff: DesignRevisionDiff?
    public let importStageResult: XcircuiteRetainedImportStageResult?

    public init(
        mutationPlan: DesignMutationPlan,
        commitExecution: XcircuiteCandidateCommitExecution,
        revisionDiff: DesignRevisionDiff?,
        importStageResult: XcircuiteRetainedImportStageResult? = nil
    ) {
        self.mutationPlan = mutationPlan
        self.commitExecution = commitExecution
        self.revisionDiff = revisionDiff
        self.importStageResult = importStageResult
    }
}
