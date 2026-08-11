import Foundation
import CircuiteFoundation
import DesignFlowKernel

struct XcircuiteResolvedActionDomainSnapshot: Sendable, Hashable {
    var snapshot: XcircuitePlanningActionDomainSnapshot
    var reference: FlowArtifactBinding
}

public enum XcircuiteActionDomainSnapshotResolutionError: Error, LocalizedError, Equatable {
    case artifactNotFound(runID: String, artifactID: String)
    case artifactIntegrityFailed(path: String, status: FlowArtifactVerificationStatus, message: String)
    case invalidArtifactReference(path: String, reason: String)
    case runMismatch(expected: String, actual: String)
    case producedByRunMismatch(expected: String, actual: String)

    public var errorDescription: String? {
        switch self {
        case .artifactNotFound(let runID, let artifactID):
            "Run \(runID) does not contain action-domain artifact \(artifactID)."
        case .artifactIntegrityFailed(let path, let status, let message):
            "Action-domain artifact \(path) failed integrity verification with status \(status.rawValue): \(message)"
        case .invalidArtifactReference(let path, let reason):
            "Action-domain artifact reference \(path) is invalid: \(reason)"
        case .runMismatch(let expected, let actual):
            "Action-domain snapshot run mismatch: expected \(expected), got \(actual)."
        case .producedByRunMismatch(let expected, let actual):
            "Action-domain artifact producer run mismatch: expected \(expected), got \(actual)."
        }
    }
}

struct XcircuiteActionDomainSnapshotResolver: Sendable {
    private let workspaceStore: XcircuiteWorkspaceStore

    init(workspaceStore: XcircuiteWorkspaceStore) {
        self.workspaceStore = workspaceStore
    }

    func loadRequiredDefault(
        manifest: FlowRunManifest,
        runID: String,
        projectRoot: URL
    ) async throws -> XcircuiteResolvedActionDomainSnapshot {
        if let existing = manifest.artifacts.first(where: {
            $0.artifactID == XcircuitePlanningArtifactStore.actionDomainArtifactID
        }) {
            return try await verifiedManifestSnapshot(
                existing,
                expectedArtifactID: XcircuitePlanningArtifactStore.actionDomainArtifactID,
                runID: runID,
                projectRoot: projectRoot
            )
        }
        if let actionSnapshot = try await latestActionSnapshot(
            runID: runID,
            projectRoot: projectRoot
        ) {
            return actionSnapshot
        }
        throw XcircuiteActionDomainSnapshotResolutionError.artifactNotFound(
            runID: runID,
            artifactID: XcircuitePlanningArtifactStore.actionDomainArtifactID
        )
    }

    func loadExplicitOrDefault(
        explicitPath: String?,
        logicalID: String?,
        manifest: FlowRunManifest,
        runID: String,
        projectRoot: URL
    ) async throws -> XcircuiteResolvedActionDomainSnapshot {
        if let explicitPath {
            return try await loadExplicitPath(
                explicitPath,
                logicalID: logicalID ?? XcircuitePlanningArtifactStore.actionDomainArtifactID,
                runID: runID
            )
        }

        let resolvedArtifactID = logicalID ?? XcircuitePlanningArtifactStore.actionDomainArtifactID
        if let existing = manifest.artifacts.first(where: { $0.artifactID == resolvedArtifactID }) {
            return try await verifiedManifestSnapshot(
                existing,
                expectedArtifactID: resolvedArtifactID,
                runID: runID,
                projectRoot: projectRoot
            )
        }
        if logicalID == nil {
            if let actionSnapshot = try await latestActionSnapshot(
                runID: runID,
                projectRoot: projectRoot
            ) {
                return actionSnapshot
            }
        }
        throw XcircuiteActionDomainSnapshotResolutionError.artifactNotFound(
            runID: runID,
            artifactID: resolvedArtifactID
        )
    }

    private func loadExplicitPath(
        _ path: String,
        logicalID: String,
        runID: String
    ) async throws -> XcircuiteResolvedActionDomainSnapshot {
        let binding = try await workspaceStore.makeArtifactBinding(
            forProjectRelativePath: path,
            logicalID: logicalID,
            kind: .other,
            format: .json
        )
        let snapshot = try await workspaceStore.readJSON(
            XcircuitePlanningActionDomainSnapshot.self,
            from: binding
        )
        guard snapshot.runID == runID else {
            throw XcircuiteActionDomainSnapshotResolutionError.runMismatch(
                expected: runID,
                actual: snapshot.runID
            )
        }
        return XcircuiteResolvedActionDomainSnapshot(snapshot: snapshot, reference: binding)
    }

    private func latestActionSnapshot(
        runID: String,
        projectRoot: URL
    ) async throws -> XcircuiteResolvedActionDomainSnapshot? {
        let ledger = try await workspaceStore.loadRunLedger(runID: runID)
        guard let reference = ledger.actions.reversed()
            .lazy
            .flatMap(\.outputs)
            .first(where: {
                $0.artifactID == XcircuitePlanningArtifactStore.actionDomainArtifactID
        }) else {
            return nil
        }
        let matches = ledger.runManifest.artifacts.filter { $0.reference == reference }
        guard matches.count == 1 else {
            return nil
        }
        return try await verifiedManifestSnapshot(
            matches[0],
            expectedArtifactID: XcircuitePlanningArtifactStore.actionDomainArtifactID,
            runID: runID,
            projectRoot: projectRoot
        )
    }

    private func verifiedManifestSnapshot(
        _ binding: FlowArtifactBinding,
        expectedArtifactID: String,
        runID: String,
        projectRoot: URL
    ) async throws -> XcircuiteResolvedActionDomainSnapshot {
        guard binding.logicalID == expectedArtifactID else {
            throw XcircuiteActionDomainSnapshotResolutionError.invalidArtifactReference(
                path: binding.path,
                reason: "artifactID does not match the requested artifact."
            )
        }
        guard binding.kind == .other, binding.format == .json else {
            throw XcircuiteActionDomainSnapshotResolutionError.invalidArtifactReference(
                path: binding.path,
                reason: "action-domain snapshots must be JSON artifacts."
            )
        }
        let snapshot: XcircuitePlanningActionDomainSnapshot
        do {
            snapshot = try await workspaceStore.readJSON(
                XcircuitePlanningActionDomainSnapshot.self,
                from: binding
            )
        } catch {
            throw XcircuiteActionDomainSnapshotResolutionError.artifactIntegrityFailed(
                path: binding.path,
                status: .unreadableArtifact,
                message: error.localizedDescription
            )
        }
        guard snapshot.runID == runID else {
            throw XcircuiteActionDomainSnapshotResolutionError.runMismatch(
                expected: runID,
                actual: snapshot.runID
            )
        }
        return XcircuiteResolvedActionDomainSnapshot(snapshot: snapshot, reference: binding)
    }

}
