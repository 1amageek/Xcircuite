import CircuiteFoundation
import DesignDatabaseCore

public protocol XcircuitePhysicalCandidateRetaining: Sendable {
    func retain(commit: XcircuiteCandidateCommitExecution,
                intent: XcircuitePhysicalCandidateRetentionIntent,
                retainedPlanArtifact: ArtifactReference,
                using handle: any DesignDatabaseHandle) async -> XcircuitePhysicalCandidateRetentionOutcome
}
