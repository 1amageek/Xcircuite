/// Assembles and retains one complete planning-to-release lineage.
///
/// Execution remains with the operation registry, DesignDatabase, FlowRuntime,
/// DesignFlowKernel, and ReleaseEngine. This type only joins their exact outputs.
public struct DefaultXcircuiteAgentLoopLineageAssembler:
    XcircuiteAgentLoopLineageAssembling
{
    private let operationRegistry: XcircuiteOperationRegistry
    private let lineageStore: XcircuiteAgentLoopLineageStore
    private let workspaceStore: XcircuiteWorkspaceStore

    public init(
        workspaceStore: XcircuiteWorkspaceStore,
        operationRegistry: XcircuiteOperationRegistry
    ) {
        self.workspaceStore = workspaceStore
        self.operationRegistry = operationRegistry
        self.lineageStore = XcircuiteAgentLoopLineageStore(
            workspaceStore: workspaceStore,
            operationRegistry: operationRegistry
        )
    }

    public func assembleAndPersist(
        _ input: XcircuiteAgentLoopLineageAssemblyInput
    ) async throws(XcircuiteAgentLoopLineageAssemblyError)
        -> XcircuiteAgentLoopLineageAssemblyResult {
        guard let registration = operationRegistry.registration(
            for: input.candidatePlan.operationKey
        ) else {
            throw .operationNotRegistered(input.candidatePlan.operationKey)
        }
        guard let revisionDiff = input.candidateMutation.revisionDiff,
              let revisionDiffArtifact = input.candidateMutationArtifacts
                .revisionDiff else {
            throw .invalidLineage(.mismatch("candidateMutation.revisionDiff"))
        }

        let lineage = XcircuiteAgentLoopLineage(
            lineageID: input.lineageID,
            runID: input.candidatePlan.runID,
            dependencyGraph: input.resolvedEditContext.dependencyGraph,
            dependencyResolutionEvidence: input.resolvedEditContext.resolutionEvidence,
            planningProblem: input.planningProblem,
            candidatePlan: input.candidatePlan,
            operationRegistration: registration,
            mutationPlan: input.candidateMutation.mutationPlan,
            commitExecution: input.candidateMutation.commitExecution,
            revisionDiff: revisionDiff,
            importStageResult: input.candidateMutation.importStageResult,
            verificationEvidence: input.verificationEvidence,
            promotionDecision: input.promotionDecision,
            promotionAuthorization: input.promotionAuthorization,
            promotionRecord: input.promotionExecution.record,
            releaseBundle: input.releaseBundle,
            artifacts: XcircuiteAgentLoopLineage.Artifacts(
                source: input.candidatePlan.mutationInputArtifact,
                dependencyGraph: input.dependencyArtifacts.graph,
                dependencyResolutionEvidence: input.dependencyArtifacts.resolutionEvidence,
                dependencyContentArtifacts: input.dependencyContentArtifacts,
                dependencyVerificationArtifacts: input
                    .dependencyVerificationArtifacts,
                planningProblem: input.planningProblemArtifact,
                candidatePlan: input.candidatePlanArtifact,
                mutationPlan: input.candidateMutationArtifacts.mutationPlan,
                commitExecution: input.candidateMutationArtifacts.commitExecution,
                revisionDiff: revisionDiffArtifact,
                importStageEvidence: input.candidateMutationArtifacts
                    .importStageEvidence,
                importStageResult: input.candidateMutationArtifacts
                    .importStageResult,
                importStageArtifacts: input.candidateMutationArtifacts
                    .importStageArtifacts,
                verificationEvidence: input.verificationEvidenceArtifact,
                promotionDecision: input.promotionPolicyArtifacts.decision,
                promotionAuthorization: input.promotionPolicyArtifacts.authorization,
                approvalArtifacts: input.approvalArtifacts,
                releaseApprovalArtifacts: input.releaseApprovalArtifacts,
                verificationArtifacts: input.verificationArtifacts,
                qualificationRecords: input.qualificationRecords,
                qualificationEvidenceArtifacts: input.qualificationEvidenceArtifacts,
                promotionRecord: input.promotionExecution.artifact,
                releaseBundle: input.releaseBundleArtifact
            )
        )

        do {
            try XcircuiteAgentLoopLineageValidator(
                operationRegistry: operationRegistry
            ).validate(lineage)
        } catch let error as XcircuiteAgentLoopLineageValidationError {
            throw .invalidLineage(error)
        } catch {
            throw .persistenceFailed(String(describing: error))
        }

        do {
            let artifact = try await lineageStore.persist(
                lineage,
                projectRoot: workspaceStore.projectRoot
            )
            return XcircuiteAgentLoopLineageAssemblyResult(
                lineage: lineage,
                artifact: artifact
            )
        } catch {
            throw .persistenceFailed(String(describing: error))
        }
    }
}
