import CircuiteFoundation
import DesignFlowKernel
import Foundation

public struct XcircuiteFlowRunArtifactPreparer: FlowRunArtifactPreparing, Sendable {
    private let projectRoot: URL
    private let toolchainProfile: XcircuiteFlowToolchainProfile?
    private let operationCatalog: XcircuiteOperationCatalog
    private let operationCatalogStore: XcircuiteOperationCatalogStore
    private let toolchainProfileArtifactStore: XcircuiteFlowToolchainProfileArtifactStore

    public init(
        projectRoot: URL,
        toolchainProfile: XcircuiteFlowToolchainProfile?,
        operationCatalog: XcircuiteOperationCatalog,
        operationCatalogStore: XcircuiteOperationCatalogStore,
        toolchainProfileArtifactStore: XcircuiteFlowToolchainProfileArtifactStore
    ) {
        self.projectRoot = projectRoot
        self.toolchainProfile = toolchainProfile
        self.operationCatalog = operationCatalog
        self.operationCatalogStore = operationCatalogStore
        self.toolchainProfileArtifactStore = toolchainProfileArtifactStore
    }

    public func prepareArtifacts(
        runID: String,
        workspaceID: FlowWorkspaceID
    ) async throws -> [FlowArtifactBinding] {
        _ = workspaceID
        var references: [FlowArtifactBinding] = []
        if let toolchainProfile {
            references.append(try await toolchainProfileArtifactStore.persistProfile(
                toolchainProfile,
                runID: runID,
                projectRoot: projectRoot
            ))
        }
        references.append(try await operationCatalogStore.persist(
            operationCatalog,
            runID: runID
        ))
        return references
    }
}
