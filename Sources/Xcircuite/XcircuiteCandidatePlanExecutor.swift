import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel

public struct XcircuiteCandidatePlanExecutor: Sendable {
    private let operationRegistry: XcircuiteOperationRegistry
    private let maximumReconciliationCheckCount: UInt32

    public init(
        operationRegistry: XcircuiteOperationRegistry,
        maximumReconciliationCheckCount: UInt32 = 3
    ) {
        self.operationRegistry = operationRegistry
        self.maximumReconciliationCheckCount = max(
            maximumReconciliationCheckCount,
            1
        )
    }

    public func execute(
        _ plan: XcircuiteCandidatePlan,
        using database: any DesignDatabaseHandle
    ) async throws(XcircuiteCandidatePlanExecutorError)
        -> XcircuiteCandidateMutationExecution {
        try validate(plan, database: database)
        guard let registration = operationRegistry.registration(
            for: plan.operationKey
        ) else {
            throw .mutationRegistrationUnavailable(plan.operationKey)
        }
        switch registration.kind {
        case .mutation:
            guard let mutation = operationRegistry.mutationRegistration(
                for: plan.operationKey
            ) else {
                throw .mutationRegistrationUnavailable(plan.operationKey)
            }
            let compiled = try await compile(
                plan,
                using: database,
                compiler: mutation.compiler
            )
            let commitExecution = try await submit(
                compiled.mutationPlan,
                candidatePlan: plan,
                allowedFacets: mutation.targetFacetIDs,
                using: database
            )
            let revisionDiff = try await revisionDiff(
                for: commitExecution,
                budget: compiled.revisionDiffBudget,
                using: database
            )
            return XcircuiteCandidateMutationExecution(
                mutationPlan: compiled.mutationPlan,
                commitExecution: commitExecution,
                revisionDiff: revisionDiff
            )
        case .stageThenImport:
            throw .stageResultRequired(plan.operationKey)
        case .stage, .policy:
            throw .mutationRegistrationUnavailable(plan.operationKey)
        }
    }

    public func execute(
        _ plan: XcircuiteCandidatePlan,
        importing retainedStageResult: XcircuiteVerifiedImportStageResult,
        using database: any DesignDatabaseHandle
    ) async throws(XcircuiteCandidatePlanExecutorError)
        -> XcircuiteCandidateMutationExecution {
        try validate(plan, database: database)
        guard let registration = operationRegistry.stageThenImportRegistration(
            for: plan.operationKey
        ) else {
            throw .stageThenImportRegistrationUnavailable(plan.operationKey)
        }
        let stageResult = retainedStageResult.result
        guard stageResult.stageID == registration.spec.stageID else {
            throw .unexpectedStageResult(
                expected: registration.spec.stageID,
                actual: stageResult.stageID
            )
        }
        guard stageResult.status == .succeeded else {
            throw .unsuccessfulStageResult(stageID: stageResult.stageID)
        }
        let compiled = try await compileImport(
            plan,
            stageResult: stageResult,
            using: database,
            planner: registration.importPlanner
        )
        let commitExecution = try await submit(
            compiled.mutationPlan,
            candidatePlan: plan,
            allowedFacets: registration.targetFacetIDs,
            using: database
        )
        let revisionDiff = try await revisionDiff(
            for: commitExecution,
            budget: compiled.revisionDiffBudget,
            using: database
        )
        return XcircuiteCandidateMutationExecution(
            mutationPlan: compiled.mutationPlan,
            commitExecution: commitExecution,
            revisionDiff: revisionDiff,
            importStageResult: retainedStageResult.evidence
        )
    }

    private func validate(
        _ plan: XcircuiteCandidatePlan,
        database: any DesignDatabaseHandle
    ) throws(XcircuiteCandidatePlanExecutorError) {
        do {
            try XcircuiteCandidatePlanValidator(
                operationRegistry: operationRegistry
            ).validate(plan)
        } catch {
            throw .invalidPlan(error)
        }
        guard database.databaseID == plan.editScope.databaseID else {
            throw .databaseHandleMismatch
        }
    }

    private func compilationRequest(
        for plan: XcircuiteCandidatePlan,
        designSchemaBundleDigest: ContentDigest
    ) -> XcircuiteMutationPlanCompilationRequest {
        XcircuiteMutationPlanCompilationRequest(
            editScope: plan.editScope,
            sourceReferences: plan.sourceReferences,
            mutationInputArtifact: plan.mutationInputArtifact,
            designSchemaBundleDigest: designSchemaBundleDigest,
            parameterHints: plan.parameterHints
        )
    }

    private func compile(
        _ plan: XcircuiteCandidatePlan,
        using database: any DesignDatabaseHandle,
        compiler: any XcircuiteMutationPlanCompiling
    ) async throws(XcircuiteCandidatePlanExecutorError) -> (
        mutationPlan: DesignMutationPlan,
        revisionDiffBudget: DesignRevisionDiffBudget
    ) {
        let snapshot = try await openBaseSnapshot(plan, using: database)
        let revisionDiffBudget: DesignRevisionDiffBudget
        do {
            revisionDiffBudget = try makeRevisionDiffBudget(snapshot)
        } catch let error {
            _ = await snapshot.close()
            throw error
        }
        do {
            let mutationPlan = try await compiler.compileMutationPlan(
                compilationRequest(
                    for: plan,
                    designSchemaBundleDigest: snapshot.designSchemaBundleDigest
                ),
                baseSnapshot: DesignReadSnapshotView(snapshot)
            )
            _ = await snapshot.close()
            return (mutationPlan, revisionDiffBudget)
        } catch {
            _ = await snapshot.close()
            throw .compilerFailed(
                operation: plan.operationKey,
                reason: String(describing: error)
            )
        }
    }

    private func compileImport(
        _ plan: XcircuiteCandidatePlan,
        stageResult: FlowStageResult,
        using database: any DesignDatabaseHandle,
        planner: any XcircuiteDesignImportPlanning
    ) async throws(XcircuiteCandidatePlanExecutorError) -> (
        mutationPlan: DesignMutationPlan,
        revisionDiffBudget: DesignRevisionDiffBudget
    ) {
        let snapshot = try await openBaseSnapshot(plan, using: database)
        let revisionDiffBudget: DesignRevisionDiffBudget
        do {
            revisionDiffBudget = try makeRevisionDiffBudget(snapshot)
        } catch let error {
            _ = await snapshot.close()
            throw error
        }
        do {
            let mutationPlan = try await planner.compileImportMutationPlan(
                stageResult: stageResult,
                request: compilationRequest(
                    for: plan,
                    designSchemaBundleDigest: snapshot.designSchemaBundleDigest
                ),
                baseSnapshot: DesignReadSnapshotView(snapshot)
            )
            _ = await snapshot.close()
            return (mutationPlan, revisionDiffBudget)
        } catch {
            _ = await snapshot.close()
            throw .compilerFailed(
                operation: plan.operationKey,
                reason: String(describing: error)
            )
        }
    }

    private func openBaseSnapshot(
        _ plan: XcircuiteCandidatePlan,
        using database: any DesignDatabaseHandle
    ) async throws(XcircuiteCandidatePlanExecutorError) -> any DesignReadSnapshot {
        let snapshot: any DesignReadSnapshot
        do {
            snapshot = try await database.openSnapshot(at: plan.editScope.baseRevision)
        } catch let error {
            throw .database(error)
        }
        guard snapshot.dependencyRootDigest == plan.editScope.dependencyRootDigest else {
            _ = await snapshot.close()
            throw .baseSnapshotScopeMismatch(field: "dependencyRootDigest")
        }
        guard snapshot.semanticDependencyGraphDigest
            == plan.editScope.semanticGraphDigest else {
            _ = await snapshot.close()
            throw .baseSnapshotScopeMismatch(field: "semanticGraphDigest")
        }
        return snapshot
    }

    private func makeRevisionDiffBudget(
        _ snapshot: any DesignReadSnapshot
    ) throws(XcircuiteCandidatePlanExecutorError) -> DesignRevisionDiffBudget {
        guard let schemaMemberCount = UInt64(
            exactly: snapshot.designSchemaBundle.members.count
        ) else {
            throw .revisionDiffBudgetUnavailable
        }
        do {
            return try DesignRevisionDiffBudget(
                maximumFacetComparisonCount: max(schemaMemberCount, 1)
            )
        } catch let error {
            throw .database(error)
        }
    }

    private func revisionDiff(
        for execution: XcircuiteCandidateCommitExecution,
        budget: DesignRevisionDiffBudget,
        using database: any DesignDatabaseHandle
    ) async throws(XcircuiteCandidatePlanExecutorError) -> DesignRevisionDiff? {
        guard case .committed(let receipt) = execution.commitResult else {
            return nil
        }
        let request: DesignRevisionDiffRequest
        do {
            request = try DesignRevisionDiffRequest(
                fromRevision: execution.editScope.baseRevision,
                toRevision: receipt.candidateRevision,
                budget: budget
            )
        } catch let error {
            throw .revisionDiffFailed(
                operation: receipt.operation,
                requestDigest: receipt.requestDigest,
                candidateRevision: receipt.candidateRevision,
                reason: error
            )
        }
        let diff: DesignRevisionDiff
        do {
            diff = try await database.diff(request)
        } catch let error {
            throw .revisionDiffFailed(
                operation: receipt.operation,
                requestDigest: receipt.requestDigest,
                candidateRevision: receipt.candidateRevision,
                reason: error
            )
        }
        guard diff.fromRevision == request.fromRevision else {
            throw .revisionDiffScopeMismatch(
                field: "fromRevision",
                candidateRevision: receipt.candidateRevision
            )
        }
        guard diff.toRevision == request.toRevision else {
            throw .revisionDiffScopeMismatch(
                field: "toRevision",
                candidateRevision: receipt.candidateRevision
            )
        }
        guard diff.resourceReport.maximumFacetComparisonCount
                == budget.maximumFacetComparisonCount,
              diff.resourceReport.facetComparisonCount
                <= budget.maximumFacetComparisonCount else {
            throw .revisionDiffScopeMismatch(
                field: "resourceReport",
                candidateRevision: receipt.candidateRevision
            )
        }
        return diff
    }

    private func submit(
        _ mutationPlan: DesignMutationPlan,
        candidatePlan: XcircuiteCandidatePlan,
        allowedFacets: Set<DesignFacetID>,
        using database: any DesignDatabaseHandle
    ) async throws(XcircuiteCandidatePlanExecutorError)
        -> XcircuiteCandidateCommitExecution {
        try validateCompiledPlan(
            mutationPlan,
            candidatePlan: candidatePlan,
            allowedFacets: allowedFacets
        )
        let requestDigest: ContentDigest
        do {
            requestDigest = try DesignMutationPlanDigest.request(
                operationID: candidatePlan.editScope.operationID,
                planDigest: mutationPlan.planDigest,
                using: SHA256ContentDigester()
            )
        } catch let error {
            throw .database(error)
        }
        let submission = DesignCommitSubmission(
            operationID: candidatePlan.editScope.operationID,
            plan: mutationPlan,
            requestDigest: requestDigest
        )
        let initialResult: DesignCommitResult
        do {
            initialResult = try await database.submit(submission)
        } catch let error {
            throw .database(error)
        }
        let expectedOperation = DesignDatabaseOperationReference(
            databaseID: database.databaseID,
            authorizationSubjectScopeID: database.authorizationSubjectScopeID,
            operationID: candidatePlan.editScope.operationID
        )
        try validateCommitResult(
            initialResult,
            expectedOperation: expectedOperation,
            requestDigest: requestDigest,
            mutationPlan: mutationPlan
        )
        let reconciled: (result: DesignCommitResult, checks: UInt32)
        switch initialResult {
        case .committed, .rejected:
            reconciled = (initialResult, 0)
        case .outcomeUnknown(let unknown):
            reconciled = try await reconcile(
                unknown,
                expectedOperation: expectedOperation,
                mutationPlan: mutationPlan,
                using: database
            )
        }
        return XcircuiteCandidateCommitExecution(
            runID: candidatePlan.runID,
            candidatePlanID: candidatePlan.planID,
            operationKey: candidatePlan.operationKey,
            handlerVersion: candidatePlan.handlerVersion,
            editScope: candidatePlan.editScope,
            mutationPlanDigest: mutationPlan.planDigest,
            requestDigest: requestDigest,
            commitResult: reconciled.result,
            verificationRequirements: candidatePlan.verificationRequirements,
            reconciliationCheckCount: reconciled.checks
        )
    }

    private func validateCompiledPlan(
        _ mutationPlan: DesignMutationPlan,
        candidatePlan: XcircuiteCandidatePlan,
        allowedFacets: Set<DesignFacetID>
    ) throws(XcircuiteCandidatePlanExecutorError) {
        let scope = candidatePlan.editScope
        guard mutationPlan.databaseID == scope.databaseID else {
            throw .compiledPlanScopeMismatch(field: "databaseID")
        }
        guard mutationPlan.baseRevision == scope.baseRevision else {
            throw .compiledPlanScopeMismatch(field: "baseRevision")
        }
        guard mutationPlan.dependencyRootDigest == scope.dependencyRootDigest else {
            throw .compiledPlanScopeMismatch(field: "dependencyRootDigest")
        }
        guard mutationPlan.semanticDependencyGraphDigest == scope.semanticGraphDigest else {
            throw .compiledPlanScopeMismatch(field: "semanticGraphDigest")
        }
        guard mutationPlan.budget.maximumPreparedWriteCount
            <= scope.budget.maximumPrimitiveMutationCount else {
            throw .compiledPlanExceedsEditBudget(
                field: "maximumPreparedWriteCount"
            )
        }
        guard mutationPlan.budget.maximumPayloadByteCount
            <= scope.budget.maximumPayloadByteCount else {
            throw .compiledPlanExceedsEditBudget(
                field: "maximumPayloadByteCount"
            )
        }
        guard mutationPlan.budget.maximumValidationReadCount
            <= scope.budget.maximumValidationWorkUnitCount else {
            throw .compiledPlanExceedsEditBudget(
                field: "maximumValidationReadCount"
            )
        }
        guard mutationPlan.segments.allSatisfy({
            allowedFacets.contains($0.targetFacet)
        }) else {
            throw .compiledPlanTargetsUnregisteredFacet
        }
    }

    private func reconcile(
        _ initialUnknown: DesignCommitUnknown,
        expectedOperation: DesignDatabaseOperationReference,
        mutationPlan: DesignMutationPlan,
        using database: any DesignDatabaseHandle
    ) async throws(XcircuiteCandidatePlanExecutorError)
        -> (result: DesignCommitResult, checks: UInt32) {
        var latestUnknown = initialUnknown
        var checkCount: UInt32 = 0
        while checkCount < maximumReconciliationCheckCount {
            checkCount += 1
            let status: DesignCommitStatus
            do {
                status = try await database.commitStatus(
                    operation: initialUnknown.operation,
                    requestDigest: initialUnknown.requestDigest
                )
            } catch let error {
                throw .database(error)
            }
            switch status {
            case .committed(let receipt):
                try validateCommitReceipt(
                    receipt,
                    expectedOperation: expectedOperation,
                    requestDigest: initialUnknown.requestDigest,
                    mutationPlan: mutationPlan
                )
                return (.committed(receipt), checkCount)
            case .rejected(let rejection):
                try validateCommitRejection(
                    rejection,
                    expectedOperation: expectedOperation,
                    requestDigest: initialUnknown.requestDigest,
                    mutationPlan: mutationPlan
                )
                return (.rejected(rejection), checkCount)
            case .outcomeUnknown(let unknown):
                try validateCommitUnknown(
                    unknown,
                    expectedOperation: expectedOperation,
                    requestDigest: initialUnknown.requestDigest
                )
                latestUnknown = unknown
            case .inProgress:
                continue
            case .notRecorded:
                throw .reconciliationLostOperation
            }
        }
        return (.outcomeUnknown(latestUnknown), checkCount)
    }

    private func validateCommitResult(
        _ result: DesignCommitResult,
        expectedOperation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest,
        mutationPlan: DesignMutationPlan
    ) throws(XcircuiteCandidatePlanExecutorError) {
        switch result {
        case .committed(let receipt):
            try validateCommitReceipt(
                receipt,
                expectedOperation: expectedOperation,
                requestDigest: requestDigest,
                mutationPlan: mutationPlan
            )
        case .rejected(let rejection):
            try validateCommitRejection(
                rejection,
                expectedOperation: expectedOperation,
                requestDigest: requestDigest,
                mutationPlan: mutationPlan
            )
        case .outcomeUnknown(let unknown):
            try validateCommitUnknown(
                unknown,
                expectedOperation: expectedOperation,
                requestDigest: requestDigest
            )
        }
    }

    private func validateCommitReceipt(
        _ receipt: DesignCommitReceipt,
        expectedOperation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest,
        mutationPlan: DesignMutationPlan
    ) throws(XcircuiteCandidatePlanExecutorError) {
        guard receipt.operation == expectedOperation else {
            throw .commitOutcomeScopeMismatch(field: "operation")
        }
        guard receipt.requestDigest == requestDigest else {
            throw .commitOutcomeScopeMismatch(field: "requestDigest")
        }
        guard receipt.planDigest == mutationPlan.planDigest else {
            throw .commitOutcomeScopeMismatch(field: "planDigest")
        }
        guard receipt.baseRevision == mutationPlan.baseRevision else {
            throw .commitOutcomeScopeMismatch(field: "baseRevision")
        }
        guard receipt.candidateRevision.databaseID == mutationPlan.databaseID,
              receipt.candidateRevision != mutationPlan.baseRevision else {
            throw .commitOutcomeScopeMismatch(field: "candidateRevision")
        }
        guard receipt.designSchemaBundleDigest
            == mutationPlan.designSchemaBundleDigest else {
            throw .commitOutcomeScopeMismatch(field: "designSchemaBundleDigest")
        }
        guard receipt.dependencyRootDigest
            == mutationPlan.dependencyRootDigest else {
            throw .commitOutcomeScopeMismatch(field: "dependencyRootDigest")
        }
        guard receipt.semanticDependencyGraphDigest
            == mutationPlan.semanticDependencyGraphDigest else {
            throw .commitOutcomeScopeMismatch(
                field: "semanticDependencyGraphDigest"
            )
        }
    }

    private func validateCommitRejection(
        _ rejection: DesignCommitRejection,
        expectedOperation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest,
        mutationPlan: DesignMutationPlan
    ) throws(XcircuiteCandidatePlanExecutorError) {
        guard rejection.operation == expectedOperation else {
            throw .commitOutcomeScopeMismatch(field: "operation")
        }
        guard rejection.requestDigest == requestDigest else {
            throw .commitOutcomeScopeMismatch(field: "requestDigest")
        }
        guard rejection.planDigest == mutationPlan.planDigest else {
            throw .commitOutcomeScopeMismatch(field: "planDigest")
        }
    }

    private func validateCommitUnknown(
        _ unknown: DesignCommitUnknown,
        expectedOperation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest
    ) throws(XcircuiteCandidatePlanExecutorError) {
        guard unknown.operation == expectedOperation else {
            throw .commitOutcomeScopeMismatch(field: "operation")
        }
        guard unknown.requestDigest == requestDigest else {
            throw .commitOutcomeScopeMismatch(field: "requestDigest")
        }
    }
}
