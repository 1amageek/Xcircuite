import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation

extension XcircuiteWorkspaceStore {
    @discardableResult
    public func persistDesignDiff(_ diff: DesignDiff) async throws -> FlowArtifactBinding {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let content = try encoder.encode(diff)
        let digest = try SHA256ContentDigester().digest(data: content, using: .sha256)
        let relativePath = try ArtifactRelativePath(
            segments: ".xcircuite/runs/\(diff.runID)/design-diffs/\(digest.hexadecimalValue).json"
                .split(separator: "/")
                .map(String.init)
        )
        let descriptor = ArtifactDescriptor(
            role: .output,
            kind: .designDiff,
            format: .json
        )
        if try await loadRunLedger(runID: diff.runID).runManifest.status.isTerminal {
            return try await persistArtifact(
                content: content,
                logicalID: "design-diff",
                relativePath: relativePath,
                descriptor: descriptor,
                runID: diff.runID,
                producer: nil,
                mode: .immutable
            )
        }
        return try persistRunArtifact(
            content: content,
            logicalID: "design-diff",
            relativePath: relativePath,
            descriptor: descriptor,
            runID: diff.runID,
            producer: nil,
            mode: .immutable,
            permitsRunControlPath: false,
            updatingLedger: { ledger in
                ledger.designDiff = diff
            }
        )
    }

    public func loadDesignDiff(runID: String) async throws -> DesignDiff {
        let ledger = try await loadRunLedger(runID: runID)
        guard let designDiff = ledger.designDiff else {
            throw XcircuiteWorkspaceStoreError.missingArtifact(
                ".xcircuite/runs/\(runID)/design-diffs"
            )
        }
        return designDiff
    }
}
