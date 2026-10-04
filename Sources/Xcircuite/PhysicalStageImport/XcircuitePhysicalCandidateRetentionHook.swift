import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore

/// Physical-only terminal retention; authority remains with the caller and handle.
public struct XcircuitePhysicalCandidateRetentionHook: XcircuitePhysicalCandidateRetaining {
    public init() {}

    public func retain(commit: XcircuiteCandidateCommitExecution,
                       intent: XcircuitePhysicalCandidateRetentionIntent,
                       retainedPlanArtifact: ArtifactReference,
                       using handle: any DesignDatabaseHandle) async -> XcircuitePhysicalCandidateRetentionOutcome {
        let revision: DesignRevisionReference?
        if case .committed(let receipt) = commit.commitResult { revision = receipt.candidateRevision }
        else { revision = nil }
        func failed(_ failure: XcircuitePhysicalCandidateRetentionFailure,
                    request: DesignRevisionRetentionRequest? = nil) -> XcircuitePhysicalCandidateRetentionOutcome {
            XcircuitePhysicalCandidateRetentionOutcome(intent: intent, candidateRevision: revision,
                request: request, failure: failure)
        }
        guard intent.schemaVersion == XcircuitePhysicalCandidateRetentionIntent.currentSchemaVersion else {
            return failed(.invalidIntentVersion(intent.schemaVersion))
        }
        guard intent.targetMountID == commit.editScope.targetMountID else { return failed(.mountMismatch) }
        guard intent.evidenceDigest == retainedPlanArtifact.digest else { return failed(.evidenceMismatch) }
        guard let revision else { return failed(.candidateNotCommitted) }
        guard revision.databaseID == handle.databaseID,
              commit.editScope.databaseID == handle.databaseID else { return failed(.databaseMismatch) }
        guard case .committed(let receipt) = commit.commitResult,
              receipt.operation.databaseID == handle.databaseID,
              receipt.operation.authorizationSubjectScopeID == handle.authorizationSubjectScopeID,
              receipt.operation.operationID == commit.editScope.operationID,
              receipt.requestDigest == commit.requestDigest else { return failed(.commitScopeMismatch) }
        let request: DesignRevisionRetentionRequest
        do {
            let digest = try DesignRevisionRetentionDigest.retainingRequest(
                operationID: intent.operationID, claimID: intent.claimID, revision: revision,
                reason: intent.reason, evidenceDigest: intent.evidenceDigest,
                using: SHA256ContentDigester())
            request = DesignRevisionRetentionRequest(operationID: intent.operationID,
                claimID: intent.claimID, revision: revision, reason: intent.reason,
                evidenceDigest: intent.evidenceDigest, requestDigest: digest)
        } catch { return failed(.requestAssemblyFailed(String(describing: error))) }
        do {
            let execution = try await XcircuiteRevisionRetentionExecutor(handle: handle).retain(request)
            return XcircuitePhysicalCandidateRetentionOutcome(intent: intent,
                candidateRevision: revision, request: request, execution: execution)
        } catch let error {
            switch error {
            case .missingAuthorizationGrant(let grant): return failed(.missingAuthorizationGrant(grant), request: request)
            case .resultMismatch(let reason): return failed(.resultMismatch(reason), request: request)
            case .reconciliationLostOperation(let operation): return failed(.reconciliationLostOperation(operation), request: request)
            case .database(let error): return failed(.database(error), request: request)
            }
        }
    }
}
