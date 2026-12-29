import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import DesignDatabaseCore
import Foundation

/// Retains terminal protection observations without changing the mutation record.
public struct XcircuitePhysicalCandidateRetentionStore: Sendable {
    private let workspaceStore: XcircuiteWorkspaceStore
    public init(workspaceStore: XcircuiteWorkspaceStore) { self.workspaceStore = workspaceStore }

    public func persist(_ outcome: XcircuitePhysicalCandidateRetentionOutcome,
        rawIntent: Data, runID: String, designChangeArtifact: FlowArtifactBinding,
        commitExecutionArtifact: FlowArtifactBinding, actor: FlowRunActor) async throws
        -> XcircuitePhysicalCandidateRetentionArtifacts {
        guard try JSONDecoder().decode(XcircuitePhysicalCandidateRetentionIntent.self, from: rawIntent) == outcome.intent else {
            throw XcircuitePhysicalStageImportError.retainedResultMismatch("Retention intent bytes")
        }
        let manifest = try await workspaceStore.loadRunManifest(runID: runID)
        guard manifest.artifacts.contains(designChangeArtifact),
              manifest.artifacts.contains(commitExecutionArtifact),
              designChangeArtifact.reference.digest == outcome.intent.evidenceDigest else {
            throw XcircuitePhysicalStageImportError.retainedResultMismatch("Retention lineage inputs")
        }
        let commit = try await workspaceStore.readJSON(XcircuiteCandidateCommitExecution.self,
            from: commitExecutionArtifact)
        let exactCandidate: DesignRevisionReference?
        if case .committed(let receipt) = commit.commitResult { exactCandidate = receipt.candidateRevision }
        else { exactCandidate = nil }
        guard commit.runID == runID, outcome.intent.targetMountID == commit.editScope.targetMountID,
              outcome.candidateRevision == exactCandidate,
              outcome.request == nil || outcome.request?.revision == exactCandidate else {
            throw XcircuitePhysicalStageImportError.retainedResultMismatch("Retention exact committed candidate")
        }
        let intent = try await persist(rawIntent, runID: runID,
            logicalID: "physical-candidate-retention-intent", role: .input, kind: .request)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let observation = try await persist(encoder.encode(outcome), runID: runID,
            logicalID: "physical-candidate-retention-outcome", role: .output, kind: .evidence)
        let status: FlowRunActionStatus
        if outcome.isProtected { status = .succeeded }
        else if outcome.failure == nil, let execution = outcome.execution {
            switch execution.status {
            case .inProgress, .outcomeUnknown: status = .partial
            case .applied, .rejected, .notRecorded: status = .failed
            }
        } else { status = .failed }
        let actionID = "physical-candidate-retention-" + observation.reference.digest.hexadecimalValue
        let expected = FlowRunActionRecord(actionID: actionID, runID: runID, actor: actor,
            actionKind: "design-change.retain-physical-candidate", status: status,
            inputs: [designChangeArtifact.reference, commitExecutionArtifact.reference, intent.reference],
            outputs: [observation.reference])
        func matches(_ value: FlowRunActionRecord) -> Bool {
            value.runID == expected.runID && value.actor == expected.actor
                && value.actionKind == expected.actionKind && value.status == expected.status
                && value.inputs == expected.inputs && value.outputs == expected.outputs
        }
        if let existing = try await workspaceStore.loadRunActions(runID: runID).first(where: { $0.actionID == actionID }) {
            guard matches(existing) else { throw XcircuitePhysicalStageImportError.retainedResultMismatch("Retention action identity") }
        } else {
            do { try await workspaceStore.appendRunAction(expected) }
            catch {
                guard let existing = try await workspaceStore.loadRunActions(runID: runID).first(where: { $0.actionID == actionID }),
                      matches(existing) else { throw error }
            }
        }
        return XcircuitePhysicalCandidateRetentionArtifacts(intent: intent, outcome: observation)
    }

    private func persist(_ content: Data, runID: String, logicalID: String,
        role: ArtifactRole, kind: ArtifactKind) async throws -> FlowArtifactBinding {
        let digest = try SHA256ContentDigester().digest(data: content, using: .sha256)
        return try await workspaceStore.persistArtifact(content: content, logicalID: logicalID,
            relativePath: ArtifactRelativePath(segments: [XcircuiteWorkspaceLayout.directoryName,
                "runs", runID, "database-candidates", "physical-retention", digest.hexadecimalValue + ".json"]),
            descriptor: ArtifactDescriptor(role: role, kind: kind, format: .json), runID: runID,
            producer: role == .output ? ProducerIdentity(kind: .library,
                identifier: "XcircuitePhysicalCandidateRetentionHook", version: "1") : nil,
            mode: .immutable)
    }
}
