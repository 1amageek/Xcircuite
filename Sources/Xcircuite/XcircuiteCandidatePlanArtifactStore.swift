import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation

public struct XcircuiteCandidatePlanArtifactStore:
    XcircuiteCandidatePlanPersisting,
    Sendable
{
    private let workspaceStore: XcircuiteWorkspaceStore
    private let operationRegistry: XcircuiteOperationRegistry
    private let digester: any ContentDigesting

    public init(
        workspaceStore: XcircuiteWorkspaceStore,
        operationRegistry: XcircuiteOperationRegistry,
        digester: any ContentDigesting = SHA256ContentDigester()
    ) {
        self.workspaceStore = workspaceStore
        self.operationRegistry = operationRegistry
        self.digester = digester
    }

    public func persist(
        _ plan: XcircuiteCandidatePlan
    ) async throws -> FlowArtifactBinding {
        do {
            try XcircuiteCandidatePlanValidator(
                operationRegistry: operationRegistry
            ).validate(plan)
        } catch let error {
            throw XcircuiteCandidatePlanArtifactStoreError.invalidPlan(error)
        }

        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let content = try encoder.encode(plan)
            let digest = try digester.digest(data: content, using: .sha256)
            return try await workspaceStore.persistArtifact(
                content: content,
                logicalID: "database-candidate-plan",
                relativePath: try ArtifactRelativePath(segments: [
                    XcircuiteWorkspaceLayout.directoryName,
                    "runs",
                    plan.runID,
                    "database-candidates",
                    "candidate-plans",
                    "\(digest.hexadecimalValue).json",
                ]),
                descriptor: ArtifactDescriptor(
                    role: .output,
                    kind: .request,
                    format: .json
                ),
                runID: plan.runID,
                producer: try ProducerIdentity(
                    kind: .library,
                    identifier: "XcircuiteRegisteredCandidatePlanBuilder",
                    version: "2"
                ),
                mode: .immutable
            )
        } catch let error as XcircuiteCandidatePlanArtifactStoreError {
            throw error
        } catch {
            throw XcircuiteCandidatePlanArtifactStoreError
                .persistenceFailed(String(describing: error))
        }
    }
}
