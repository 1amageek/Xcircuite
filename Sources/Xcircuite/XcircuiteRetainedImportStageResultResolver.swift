import DesignFlowKernel
import Foundation

/// Resolves one exact stage result from the immutable artifacts retained by a
/// flow run. It does not execute the stage or infer a different run.
public struct XcircuiteRetainedImportStageResultResolver: Sendable {
    private static let maximumResultByteCount: UInt64 = 16 * 1_024 * 1_024

    private let workspaceStore: XcircuiteWorkspaceStore

    public init(workspaceStore: XcircuiteWorkspaceStore) {
        self.workspaceStore = workspaceStore
    }

    public func resolve(
        runID: String,
        stageID: String,
        maximumReferencedArtifactByteCount: UInt64
    ) async throws(XcircuiteRetainedImportStageResultResolutionError)
        -> XcircuiteVerifiedImportStageResult {
        do {
            try FlowIdentifierValidator().validate(runID, kind: .runID)
            try FlowIdentifierValidator().validate(stageID, kind: .stageID)
        } catch {
            throw .invalidIdentity(String(describing: error))
        }

        let manifest: FlowRunManifest
        do {
            manifest = try await workspaceStore.loadRunManifest(runID: runID)
        } catch {
            throw .retainedResultReadFailed(
                logicalID: "\(stageID)-result",
                reason: String(describing: error)
            )
        }
        guard manifest.status.isTerminal else {
            throw .sourceRunNotTerminal(
                runID: runID,
                status: manifest.status
            )
        }
        let logicalID = "\(stageID)-result"
        let matches = manifest.artifacts.filter {
            $0.logicalID == logicalID
                && $0.role == .output
                && $0.kind == .other
                && $0.format == .json
        }
        guard matches.count == 1, let artifact = matches.first else {
            throw .retainedResultCount(stageID: stageID, count: matches.count)
        }
        guard artifact.reference.byteCount <= Self.maximumResultByteCount else {
            throw .retainedResultTooLarge(
                logicalID: logicalID,
                actual: artifact.reference.byteCount,
                maximum: Self.maximumResultByteCount
            )
        }
        if case .local(_, _, let relativePath) = artifact.availability {
            let expectedPath = ".xcircuite/runs/\(runID)/stages/\(stageID)/result.json"
            guard relativePath.stringValue == expectedPath else {
                throw .retainedResultLocationMismatch(stageID: stageID)
            }
        }

        let content: Data
        do {
            content = try await workspaceStore.loadArtifactContent(for: artifact)
        } catch {
            throw .retainedResultReadFailed(
                logicalID: logicalID,
                reason: String(describing: error)
            )
        }
        let result: FlowStageResult
        do {
            result = try JSONDecoder().decode(FlowStageResult.self, from: content)
        } catch {
            throw .retainedResultDecodeFailed(
                logicalID: logicalID,
                reason: String(describing: error)
            )
        }
        guard result.stageID == stageID else {
            throw .retainedResultIdentityMismatch(
                expected: stageID,
                actual: result.stageID
            )
        }
        var consumedByteCount: UInt64 = 0
        for referencedArtifact in result.artifacts {
            let (nextByteCount, overflow) = consumedByteCount.addingReportingOverflow(
                referencedArtifact.reference.byteCount
            )
            guard !overflow,
                  nextByteCount <= maximumReferencedArtifactByteCount else {
                throw .referencedArtifactBudgetExceeded(
                    actual: overflow ? UInt64.max : nextByteCount,
                    maximum: maximumReferencedArtifactByteCount
                )
            }
            guard manifest.artifacts.contains(referencedArtifact) else {
                throw .referencedArtifactNotRetained(
                    logicalID: referencedArtifact.logicalID
                )
            }
            do {
                _ = try await workspaceStore.loadArtifactContent(
                    for: referencedArtifact
                )
            } catch {
                throw .retainedResultReadFailed(
                    logicalID: referencedArtifact.logicalID,
                    reason: String(describing: error)
                )
            }
            consumedByteCount = nextByteCount
        }
        do {
            return XcircuiteVerifiedImportStageResult(
                evidence: try XcircuiteRetainedImportStageResult(
                    sourceRunID: runID,
                    result: result,
                    artifact: artifact
                )
            )
        } catch {
            throw .retainedResultInvalid(String(describing: error))
        }
    }
}
