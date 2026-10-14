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
        let result: FlowRunResult
        do {
            result = try await orchestrator.run(
                request: operationRequest,
                toolRegistry: toolRegistry,
                healthResults: healthResults,
                executors: executors,
                artifactPreparer: artifactPreparer
            )
        } catch {
            try await rethrowWithPendingCleanup(error)
        }
        let pending = await workspaceStore.takePendingProcessCleanupFailures()
        guard pending.isEmpty else { throw XcircuitePendingProcessCleanupError(failures: pending) }
        return result
    }

    public func resume(request: FlowRunResumeRequest) async throws -> FlowRunResumeResult {
        let resumePreparer = XcircuiteProfileResumeArtifactPreparer(workspaceStore: workspaceStore,
            verifiers: profileResumeVerifiers, toolRegistry: toolRegistry, healthResults: healthResults)
        let profileRecord = toolchainProfileRecord(runID: request.runID)
        let result: FlowRunResumeResult
        do {
            result = try await resumer.resumeRun(
                request: request,
                toolRegistry: toolRegistry,
                healthResults: healthResults,
                executors: executors,
                toolchainProfile: profileRecord,
                artifactPreparer: resumePreparer
            )
        } catch {
            try await rethrowWithPendingCleanup(error)
        }
        let pending = await workspaceStore.takePendingProcessCleanupFailures()
        guard pending.isEmpty else { throw XcircuitePendingProcessCleanupError(failures: pending) }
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

    private func rethrowWithPendingCleanup(_ error: any Error) async throws -> Never {
        let pending = await workspaceStore.takePendingProcessCleanupFailures()
        guard !pending.isEmpty else { throw error }
        let issues = (error as? XcircuitePendingProcessCleanupError)?.secondaryIssues
            ?? [String(describing: error)]
        throw XcircuitePendingProcessCleanupError(failures: pending, secondaryIssues: issues)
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
