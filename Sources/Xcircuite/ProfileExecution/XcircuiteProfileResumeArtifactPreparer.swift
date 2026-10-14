import DesignFlowKernel
import CircuiteFoundation
import ToolQualification

/// Fresh preparation follows durable atomic resume admission.
struct XcircuiteProfileResumeArtifactPreparer: FlowRunArtifactPreparing {
    let workspaceStore: XcircuiteWorkspaceStore
    let verifiers: [any ProfileExecutionResuming]
    let toolRegistry: ToolRegistry
    let healthResults: [String: ToolHealthCheckResult]

    func prepareArtifacts(runID: String, workspaceID: FlowWorkspaceID) async throws -> [FlowArtifactBinding] {
        let ledger = try await workspaceStore.loadAttestedRunLedger(runID: runID)
        let context = FlowExecutionContext(workspaceID: workspaceID, runID: runID,
            infrastructure: workspaceStore, toolRegistry: toolRegistry, healthResults: healthResults)
        for stage in ledger.stages {
            if stage.artifacts.contains(where: { $0.logicalID == "profile-execution-record" }) {
                guard let verifier = verifiers.first(where: { $0.stageID == stage.stageID }) else {
                    throw ProfileExecutionError.resumeMismatch("profile executor removed")
                }
                try await verifier.verifyReuse(stage: stage, context: context, store: workspaceStore)
            } else if stage.status == .succeeded, verifiers.contains(where: { $0.stageID == stage.stageID }) {
                throw ProfileExecutionError.resumeMismatch("successful profile stage has no retained record")
            }
        }
        return []
    }
}
