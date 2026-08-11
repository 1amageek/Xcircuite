import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation

public struct XcircuiteWorkspaceDependencyArtifactStore: Sendable {
    private let workspaceStore: XcircuiteWorkspaceStore

    public init(workspaceStore: XcircuiteWorkspaceStore) {
        self.workspaceStore = workspaceStore
    }

    public func persist(
        _ context: XcircuiteResolvedDesignEditContext,
        runID: String
    ) async throws -> XcircuiteWorkspaceDependencyArtifacts {
        let graphData = try context.dependencyGraph.canonicalData()
        let evidenceData = try context.resolutionEvidence.canonicalData()
        let digester = SHA256ContentDigester()
        let graphContentDigest = try digester.digest(data: graphData)
        let evidenceContentDigest = try digester.digest(data: evidenceData)
        guard evidenceContentDigest
            == context.editScope.resolutionEvidenceDigest else {
            throw XcircuiteWorkspaceEditScopeError.resolvedContextMismatch
        }
        let producer = try ProducerIdentity(
            kind: .library,
            identifier: "XcircuiteWorkspaceRuntime",
            version: "1"
        )
        let graphArtifact = try await workspaceStore.persistArtifact(
            content: graphData,
            logicalID: "resolved-design-dependency-graph",
            relativePath: try ArtifactRelativePath(segments: [
                XcircuiteWorkspaceLayout.directoryName,
                "runs",
                runID,
                "database-candidates",
                "dependency-resolution",
                "graphs",
                "\(graphContentDigest.hexadecimalValue).json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .evidence,
                format: .json
            ),
            runID: runID,
            producer: producer,
            mode: .immutable
        )
        let evidenceArtifact = try await workspaceStore.persistArtifact(
            content: evidenceData,
            logicalID: "design-dependency-resolution-evidence",
            relativePath: try ArtifactRelativePath(segments: [
                XcircuiteWorkspaceLayout.directoryName,
                "runs",
                runID,
                "database-candidates",
                "dependency-resolution",
                "evidence",
                "\(evidenceContentDigest.hexadecimalValue).json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .evidence,
                format: .json
            ),
            runID: runID,
            producer: producer,
            mode: .immutable
        )
        return XcircuiteWorkspaceDependencyArtifacts(
            graph: graphArtifact,
            resolutionEvidence: evidenceArtifact
        )
    }
}
