import CircuiteFoundation
import DesignDatabaseCore
import CircuiteFoundationCrypto

/// An unresolved or rejected retention result never means the revision is protected.
public struct XcircuitePhysicalCandidateRetentionOutcome: Codable, Sendable, Equatable {
    public let intent: XcircuitePhysicalCandidateRetentionIntent
    public let candidateRevision: DesignRevisionReference?
    public let request: DesignRevisionRetentionRequest?
    public let execution: XcircuiteRevisionRetentionExecution?
    public let failure: XcircuitePhysicalCandidateRetentionFailure?

    public var isProtected: Bool {
        guard failure == nil, let candidateRevision, let request,
              request.revision == candidateRevision, let execution,
              execution.operationKind == .retain,
              case .applied(let receipt) = execution.status else { return false }
        guard request.operationID == intent.operationID, request.claimID == intent.claimID,
              request.reason == intent.reason, request.evidenceDigest == intent.evidenceDigest,
              receipt.operation.operationID == request.operationID,
              receipt.operation.databaseID == candidateRevision.databaseID,
              receipt.revision == candidateRevision, receipt.claimID == request.claimID,
              receipt.state == .active else { return false }
        // Decoded observations must retain the same public digest binding as live results.
        do {
            let requestDigest = try DesignRevisionRetentionDigest.retainingRequest(
                operationID: request.operationID, claimID: request.claimID,
                revision: request.revision, reason: request.reason,
                evidenceDigest: request.evidenceDigest, using: SHA256ContentDigester())
            let outcomeDigest = try DesignRevisionRetentionDigest.appliedOutcome(
                operation: receipt.operation, requestDigest: requestDigest,
                claimID: receipt.claimID, revision: receipt.revision,
                generation: receipt.generation, reachabilityGeneration: receipt.reachabilityGeneration,
                state: receipt.state, using: SHA256ContentDigester())
            return request.requestDigest == requestDigest && receipt.outcomeDigest == outcomeDigest
        } catch { return false }
    }

    init(intent: XcircuitePhysicalCandidateRetentionIntent,
         candidateRevision: DesignRevisionReference?, request: DesignRevisionRetentionRequest? = nil,
         execution: XcircuiteRevisionRetentionExecution? = nil,
         failure: XcircuitePhysicalCandidateRetentionFailure? = nil) {
        self.intent = intent; self.candidateRevision = candidateRevision
        self.request = request; self.execution = execution; self.failure = failure
    }
}
