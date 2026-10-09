import DesignFlowKernel
import CircuiteFoundation
import Foundation
import ToolQualification

public struct XcircuiteFlowRuntime: Sendable {
    public let toolRegistry: ToolRegistry
    public let healthResults: [String: ToolHealthCheckResult]
    public let operationRegistry: XcircuiteOperationRegistry
    private let executors: [any FlowStageExecutor]
    private let profileResumeVerifiers: [any ProfileExecutionResuming]
    private let toolchainProfile: XcircuiteFlowToolchainProfile?
    private let orchestrator: DefaultFlowOrchestrator
    private let resumer: DefaultFlowRunResumer
    private let planningArtifactStore: XcircuitePlanningArtifactStore
    private let toolchainProfileArtifactStore: XcircuiteFlowToolchainProfileArtifactStore
    private let workspaceStore: XcircuiteWorkspaceStore

    public init(
        toolRegistry: ToolRegistry,
        healthResults: [String: ToolHealthCheckResult],
        executors: [any FlowStageExecutor],
        operationRegistry: XcircuiteOperationRegistry = .empty,
        workspaceStore: XcircuiteWorkspaceStore,
        toolchainProfile: XcircuiteFlowToolchainProfile? = nil,
        orchestrator: DefaultFlowOrchestrator? = nil,
        resumer: DefaultFlowRunResumer? = nil,
        planningArtifactStore: XcircuitePlanningArtifactStore? = nil,
        toolchainProfileArtifactStore: XcircuiteFlowToolchainProfileArtifactStore? = nil
    ) throws {
        let progressStore = FlowRunProgressStore(persistence: workspaceStore)
        let runtimeProducer = try XcircuiteRuntimeProducerIdentity.current()
        let resolvedOrchestrator: DefaultFlowOrchestrator
        if let orchestrator {
            resolvedOrchestrator = orchestrator
        } else {
            resolvedOrchestrator = DefaultFlowOrchestrator(
                infrastructure: workspaceStore,
                ledgerPersistence: workspaceStore,
                producer: runtimeProducer,
                progressStore: progressStore
            )
        }
        let attestedLedgerLoader = XcircuiteAttestedRunLedgerLoader(
            workspaceStore: workspaceStore
        )
        let reviewBundler = DefaultFlowRunReviewBundler(
            loader: workspaceStore,
            persistence: workspaceStore
        )
        let inspector = DefaultFlowRunLedgerInspector(reviewBundler: reviewBundler)
        self.toolRegistry = toolRegistry
        self.healthResults = healthResults
        self.operationRegistry = operationRegistry
        self.profileResumeVerifiers = executors.compactMap { $0 as? any ProfileExecutionResuming }
        self.executors = executors.map {
            XcircuiteCandidateAttestingFlowStageExecutor(
                wrapped: $0,
                producer: runtimeProducer
            )
        }
        self.toolchainProfile = toolchainProfile
        self.orchestrator = resolvedOrchestrator
        self.resumer = resumer ?? DefaultFlowRunResumer(
            loader: attestedLedgerLoader,
            orchestrator: resolvedOrchestrator,
            inspector: inspector,
            artifactPersistence: workspaceStore,
            artifactLocationValidator: DefaultFlowRunArtifactLocationValidator(
                storagePrefix: ".xcircuite"
            )
        )
        self.planningArtifactStore = planningArtifactStore
            ?? XcircuitePlanningArtifactStore(
                workspaceStore: workspaceStore,
                snapshotBuilder: XcircuiteActionDomainSnapshotBuilder(
                    operationRegistry: operationRegistry
                )
            )
        self.toolchainProfileArtifactStore = toolchainProfileArtifactStore
            ?? XcircuiteFlowToolchainProfileArtifactStore(workspaceStore: workspaceStore)
        self.workspaceStore = workspaceStore
    }

    public init(
        descriptors: [ToolDescriptor],
        healthResults: [String: ToolHealthCheckResult],
        executors: [any FlowStageExecutor],
        operationRegistry: XcircuiteOperationRegistry = .empty,
        workspaceStore: XcircuiteWorkspaceStore,
        toolchainProfile: XcircuiteFlowToolchainProfile? = nil,
        orchestrator: DefaultFlowOrchestrator? = nil,
        resumer: DefaultFlowRunResumer? = nil,
        planningArtifactStore: XcircuitePlanningArtifactStore? = nil,
        toolchainProfileArtifactStore: XcircuiteFlowToolchainProfileArtifactStore? = nil
    ) throws {
        try self.init(
            toolRegistry: try ToolRegistry(descriptors: descriptors),
            healthResults: healthResults,
            executors: executors,
            operationRegistry: operationRegistry,
            workspaceStore: workspaceStore,
            toolchainProfile: toolchainProfile,
            orchestrator: orchestrator,
            resumer: resumer,
            planningArtifactStore: planningArtifactStore,
            toolchainProfileArtifactStore: toolchainProfileArtifactStore
        )
    }

    public func run(request: FlowOperationRequest) async throws -> FlowRunResult {
        let operationRequest = requestWithToolchainProfile(request)
        let artifactPreparer = flowRunArtifactPreparer()
        let result = try await orchestrator.run(
            request: operationRequest,
            toolRegistry: toolRegistry,
            healthResults: healthResults,
            executors: executors,
            artifactPreparer: artifactPreparer
        )
        return result
    }

    public func resume(request: FlowRunResumeRequest) async throws -> FlowRunResumeResult {
        do {
            let ledger = try await workspaceStore.loadAttestedRunLedger(runID: request.runID)
            let context = FlowExecutionContext(workspaceID: request.workspaceID, runID: request.runID,
                infrastructure: workspaceStore, toolRegistry: toolRegistry, healthResults: healthResults)
            for stage in ledger.stages where stage.status == .succeeded {
                if stage.artifacts.contains(where: { $0.logicalID == "profile-execution-record" }) {
                    guard let verifier = profileResumeVerifiers.first(where: { $0.stageID == stage.stageID }) else {
                        throw ProfileExecutionError.resumeMismatch("profile executor removed")
                    }
                    try await verifier.verifyReuse(stage: stage, context: context, store: workspaceStore)
                } else if profileResumeVerifiers.contains(where: { $0.stageID == stage.stageID }) {
                    throw ProfileExecutionError.resumeMismatch("successful profile stage has no retained record")
                }
            }
        }
        let profileRecord = toolchainProfileRecord(runID: request.runID)
        let result = try await resumer.resumeRun(
            request: request,
            toolRegistry: toolRegistry,
            healthResults: healthResults,
            executors: executors,
            toolchainProfile: profileRecord,
            artifactPreparer: nil
        )
        let reviewBundler = DefaultFlowRunReviewBundler(
            loader: workspaceStore,
            persistence: workspaceStore
        )
        let summary = try await DefaultFlowRunLedgerInspector(reviewBundler: reviewBundler).inspectRun(
            runID: request.runID,
            workspaceID: request.workspaceID
        )
        return FlowRunResumeResult(result: result.result, summary: summary)
    }

    private func requestWithToolchainProfile(_ request: FlowOperationRequest) -> FlowOperationRequest {
        guard let profileRecord = toolchainProfileRecord(runID: request.runID) else {
            return request
        }
        var operationRequest = request
        operationRequest.toolchainProfile = profileRecord
        return operationRequest
    }

    private func toolchainProfileRecord(runID: String) -> FlowToolchainProfileRecord? {
        guard let toolchainProfile else {
            return nil
        }
        return toolchainProfile.flowToolchainRecord(
            profileArtifactPath: XcircuiteFlowToolchainProfileArtifactStore.profileArtifactPath(runID: runID)
        )
    }

    private func flowRunArtifactPreparer() -> XcircuiteFlowRunArtifactPreparer {
        XcircuiteFlowRunArtifactPreparer(
            projectRoot: workspaceStore.projectRoot,
            toolchainProfile: toolchainProfile,
            planningArtifactStore: planningArtifactStore,
            toolchainProfileArtifactStore: toolchainProfileArtifactStore
        )
    }

}
