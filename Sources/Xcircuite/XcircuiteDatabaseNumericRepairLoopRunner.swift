import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel
import Foundation

public struct XcircuiteDatabaseNumericRepairLoopRunner:
    XcircuiteDatabaseNumericRepairLoopRunning
{
    private let workspaceStore: XcircuiteWorkspaceStore
    private let candidateGenerator: XcircuiteParameterCandidateGenerator
    private let digester: any ContentDigesting

    public init(
        workspaceStore: XcircuiteWorkspaceStore,
        artifactStore: XcircuitePlanningArtifactStore,
        digester: any ContentDigesting = SHA256ContentDigester()
    ) {
        self.workspaceStore = workspaceStore
        self.candidateGenerator = XcircuiteParameterCandidateGenerator(
            workspaceStore: workspaceStore,
            artifactStore: artifactStore
        )
        self.digester = digester
    }

    public func run(
        _ request: XcircuiteDatabaseNumericRepairLoopRequest,
        using database: any DesignDatabaseHandle
    ) async throws(XcircuiteDatabaseNumericRepairLoopError)
        -> XcircuiteDatabaseNumericRepairLoopResult {
        try validate(request, database: database)
        let generated = try await selectCandidates(request, using: database)
        guard !generated.candidates.isEmpty else {
            throw .candidateGenerationProducedNoCandidates
        }
        let candidateSetArtifact = try await persistProjectJSON(
            generated.candidates,
            logicalID: "database-numeric-repair-candidate-set",
            fileName: "candidate-set.json",
            parentRunID: request.planningProblem.runID,
            kind: .report
        )
        let operationRegistry: XcircuiteOperationRegistry
        do {
            operationRegistry = try request.runtimeSpec.makeOperationRegistry(
                mutationInputReader: workspaceStore
            )
        } catch {
            throw .runtimeSpecInvalid(String(describing: error))
        }
        let candidateExecutor = XcircuiteDatabaseNumericRepairCandidateExecutor(
            workspaceStore: workspaceStore,
            operationRegistry: operationRegistry
        )
        let verifier = XcircuiteCircuitCandidateVerifier(
            workspaceStore: workspaceStore
        )
        let lvsTopCell = try requiredLVSTopCell(request.runtimeSpec)
        let candidates = Array(
            generated.candidates.prefix(request.maximumIterationCount)
        )
        var iterations: [XcircuiteDatabaseNumericRepairLoopIteration] = []
        iterations.reserveCapacity(candidates.count)
        var status: XcircuiteDatabaseNumericRepairLoopStatus = .exhausted

        for (offset, sourceCandidate) in candidates.enumerated() {
            let iterationIndex = offset + 1
            let identity = try childIdentity(
                request: request,
                candidate: sourceCandidate,
                iterationIndex: iterationIndex
            )
            try await createChildRun(
                runID: identity.runID,
                parentRunID: request.planningProblem.runID,
                actor: request.actor
            )
            let editScope = try childEditScope(
                request.editScope,
                operationID: identity.operationID,
                iterationIndex: iterationIndex
            )
            let problem = rebasedProblem(
                request.planningProblem,
                runID: identity.runID,
                problemID: identity.problemID
            )
            let candidate = rebasedCandidate(
                sourceCandidate,
                runID: identity.runID,
                problemID: identity.problemID,
                candidateID: identity.candidateID
            )
            let candidateResult: XcircuiteDatabaseNumericRepairCandidateResult
            do {
                candidateResult = try await candidateExecutor.execute(
                    XcircuiteDatabaseNumericRepairCandidateRequest(
                        iterationIndex: iterationIndex,
                        planningProblem: problem,
                        parameterCandidate: candidate,
                        editScope: editScope,
                        sourceNetlistArtifact: request.sourceNetlistArtifact,
                        lvsTopCell: lvsTopCell,
                        actor: request.actor
                    ),
                    using: database
                )
            } catch let error {
                let diagnostics = [FlowDiagnostic(
                    severity: .error,
                    code: "candidate-preparation-failed",
                    message: String(describing: error)
                )]
                do {
                    try await finalizeChildRun(
                        runID: identity.runID,
                        stageID: "candidate.preparation",
                        executorToolID: "xcircuite-candidate-planner",
                        artifacts: [],
                        status: .failed,
                        stageStatus: .failed,
                        diagnostics: diagnostics
                    )
                } catch let finalization {
                    throw .candidateExecutionAndFinalizationFailed(
                        iterationIndex: iterationIndex,
                        error: error,
                        finalization: String(describing: finalization)
                    )
                }
                throw .candidateExecutionFailed(
                    iterationIndex: iterationIndex,
                    error: error
                )
            }

            switch candidateResult.mutationExecution.commitExecution.commitResult {
            case .rejected(let rejection):
                let diagnostics = [FlowDiagnostic(
                    severity: .error,
                    code: "candidate-commit-rejected",
                    message: String(describing: rejection.reason)
                )]
                try await finalizeChildRun(
                    runID: identity.runID,
                    stageID: "candidate.commit",
                    executorToolID: "design-database-runtime",
                    artifacts: [candidateResult.mutationArtifacts.commitExecution],
                    status: .failed,
                    stageStatus: .failed,
                    diagnostics: diagnostics
                )
                iterations.append(XcircuiteDatabaseNumericRepairLoopIteration(
                    iterationIndex: iterationIndex,
                    childRunID: identity.runID,
                    childOperationID: identity.operationID,
                    sourceCandidate: sourceCandidate,
                    status: .commitRejected,
                    candidateResult: candidateResult,
                    verificationOutcome: nil,
                    diagnostics: diagnostics
                ))
            case .outcomeUnknown:
                let diagnostics = [FlowDiagnostic(
                    severity: .error,
                    code: "candidate-commit-outcome-unknown",
                    message: "The candidate commit outcome remains unknown and requires reconciliation."
                )]
                try await finalizeChildRun(
                    runID: identity.runID,
                    stageID: "candidate.commit",
                    executorToolID: "design-database-runtime",
                    artifacts: [candidateResult.mutationArtifacts.commitExecution],
                    status: .blocked,
                    stageStatus: .blocked,
                    diagnostics: diagnostics
                )
                iterations.append(XcircuiteDatabaseNumericRepairLoopIteration(
                    iterationIndex: iterationIndex,
                    childRunID: identity.runID,
                    childOperationID: identity.operationID,
                    sourceCandidate: sourceCandidate,
                    status: .outcomeUnknown,
                    candidateResult: candidateResult,
                    verificationOutcome: nil,
                    diagnostics: diagnostics
                ))
                status = .outcomeUnknown
            case .committed:
                let outcome: XcircuiteCircuitCandidateVerificationOutcome
                do {
                    outcome = try await verifier.verify(
                        XcircuiteCircuitCandidateVerificationRequest(
                            candidate: candidateResult,
                            runtimeSpec: request.runtimeSpec,
                            workspaceID: request.workspaceID,
                            actor: request.actor,
                            maximumArtifactByteCount: request
                                .maximumVerificationArtifactByteCount,
                            allowExistingRun: true
                        )
                    )
                } catch let error {
                    let diagnostics = [FlowDiagnostic(
                        severity: .error,
                        code: "candidate-verification-dispatch-failed",
                        message: String(describing: error)
                    )]
                    do {
                        try await finalizeChildRun(
                            runID: identity.runID,
                            stageID: "candidate.verification-dispatch",
                            executorToolID: "xcircuite-flow-runtime",
                            artifacts: [
                                candidateResult.mutationArtifacts.commitExecution,
                            ],
                            status: .blocked,
                            stageStatus: .blocked,
                            diagnostics: diagnostics
                        )
                    } catch let finalization {
                        throw .verificationAndFinalizationFailed(
                            iterationIndex: iterationIndex,
                            error: error,
                            finalization: String(describing: finalization)
                        )
                    }
                    throw .verificationFailed(
                        iterationIndex: iterationIndex,
                        error: error
                    )
                }
                switch outcome {
                case .accepted(let accepted):
                    let diagnostics = accepted.dispatchResult.flowResult.stages
                        .flatMap(\.diagnostics)
                    iterations.append(XcircuiteDatabaseNumericRepairLoopIteration(
                        iterationIndex: iterationIndex,
                        childRunID: identity.runID,
                        childOperationID: identity.operationID,
                        sourceCandidate: sourceCandidate,
                        status: .accepted,
                        candidateResult: candidateResult,
                        verificationOutcome: outcome,
                        diagnostics: diagnostics
                    ))
                    status = .accepted
                case .rejected(let rejection):
                    let diagnostics = rejection.stageResults.flatMap(\.diagnostics)
                    iterations.append(XcircuiteDatabaseNumericRepairLoopIteration(
                        iterationIndex: iterationIndex,
                        childRunID: identity.runID,
                        childOperationID: identity.operationID,
                        sourceCandidate: sourceCandidate,
                        status: .verificationRejected,
                        candidateResult: candidateResult,
                        verificationOutcome: outcome,
                        diagnostics: diagnostics
                    ))
                }
            }
            if status == .accepted || status == .outcomeUnknown {
                break
            }
        }

        let record = XcircuiteDatabaseNumericRepairLoopRecord(
            status: status,
            parentRunID: request.planningProblem.runID,
            databaseID: request.editScope.databaseID,
            baseRevision: request.editScope.baseRevision,
            parentOperationID: request.editScope.operationID,
            candidateSetArtifact: candidateSetArtifact,
            iterations: iterations.map(iterationRecord)
        )
        let recordArtifact = try await persistProjectJSON(
            record,
            logicalID: "database-numeric-repair-loop-record",
            fileName: "loop-record.json",
            parentRunID: request.planningProblem.runID,
            kind: .report
        )
        return XcircuiteDatabaseNumericRepairLoopResult(
            status: status,
            parentRunID: request.planningProblem.runID,
            candidateSetArtifact: candidateSetArtifact,
            iterations: iterations,
            record: record,
            recordArtifact: recordArtifact
        )
    }

    private func selectCandidates(
        _ request: XcircuiteDatabaseNumericRepairLoopRequest,
        using database: any DesignDatabaseHandle
    ) async throws(XcircuiteDatabaseNumericRepairLoopError)
        -> XcircuiteParameterCandidateGenerator.ParameterCandidateGeneration {
        let baseline: ExactParameterBaseline
        do {
            let state = try await XcircuiteDatabaseNumericRepairCandidateExecutor.readBaseState(
                scope: request.editScope,
                source: request.sourceNetlistArtifact,
                database: database
            )
            baseline = ExactParameterBaseline(state)
        } catch {
            throw .candidateSelectionFailed(error)
        }
        return candidateGenerator.makeRepairCandidates(
            problem: request.planningProblem,
            strategy: request.candidateStrategy,
            maxCandidates: request.maximumCandidateCount,
            excludingUnchanged: baseline.matches
        )
    }

    private func validate(
        _ request: XcircuiteDatabaseNumericRepairLoopRequest,
        database: any DesignDatabaseHandle
    ) throws(XcircuiteDatabaseNumericRepairLoopError) {
        guard request.maximumCandidateCount > 0 else {
            throw .invalidMaximumCandidateCount(request.maximumCandidateCount)
        }
        guard request.maximumIterationCount > 0 else {
            throw .invalidMaximumIterationCount(request.maximumIterationCount)
        }
        guard request.maximumVerificationArtifactByteCount > 0 else {
            throw .zeroVerificationArtifactBudget
        }
        guard request.editScope.databaseID == database.databaseID else {
            throw .databaseHandleMismatch
        }
        do {
            try FlowIdentifierValidator().validate(
                request.planningProblem.runID,
                kind: .runID
            )
            try request.runtimeSpec.validate(
                projectRoot: workspaceStore.projectRoot
            )
        } catch {
            throw .runtimeSpecInvalid(String(describing: error))
        }
    }

    private func requiredLVSTopCell(
        _ runtimeSpec: XcircuiteFlowRuntimeSpec
    ) throws(XcircuiteDatabaseNumericRepairLoopError) -> String {
        let matches = runtimeSpec.executors.compactMap { executor -> String? in
            guard case .nativeLVS(let spec) = executor,
                  spec.stageID == "signoff.lvs" else {
                return nil
            }
            return spec.topCell
        }
        guard matches.count == 1, let topCell = matches.first else {
            throw .runtimeSpecInvalid(
                "Numeric repair requires exactly one signoff.lvs executor."
            )
        }
        return topCell
    }

    private func childIdentity(
        request: XcircuiteDatabaseNumericRepairLoopRequest,
        candidate: XcircuiteParameterCandidate,
        iterationIndex: Int
    ) throws(XcircuiteDatabaseNumericRepairLoopError) -> (
        runID: String,
        operationID: DesignDatabaseOperationID,
        problemID: String,
        candidateID: String
    ) {
        do {
            let content = Data(
                "\(request.planningProblem.runID)|\(request.editScope.operationID.rawValue)|\(candidate.candidateID)|\(iterationIndex)"
                    .utf8
            )
            let digest = try digester.digest(data: content, using: .sha256)
            let token = String(digest.hexadecimalValue.prefix(40))
            let runID = "numeric-repair-\(token)-\(iterationIndex)"
            try FlowIdentifierValidator().validate(runID, kind: .runID)
            return (
                runID: runID,
                operationID: try DesignDatabaseOperationID(
                    rawValue: "numeric-repair.\(token).\(iterationIndex)"
                ),
                problemID: "numeric-problem-\(token)",
                candidateID: "numeric-candidate-\(token)"
            )
        } catch {
            throw .identityDerivationFailed(
                iterationIndex: iterationIndex,
                reason: String(describing: error)
            )
        }
    }

    private func createChildRun(
        runID: String,
        parentRunID: String,
        actor: FlowRunActor
    ) async throws(XcircuiteDatabaseNumericRepairLoopError) {
        let exists: Bool
        do {
            _ = try await workspaceStore.loadRunLedger(runID: runID)
            exists = true
        } catch FlowRunLedgerPersistenceError.resumeTargetNotFound {
            exists = false
        } catch {
            throw .childRunInspectionFailed(
                runID: runID,
                reason: String(describing: error)
            )
        }
        guard !exists else {
            throw .childRunAlreadyExists(runID)
        }
        do {
            let now = Date()
            let manifest = try FlowRunManifest(
                runID: runID,
                status: .created,
                actor: actor,
                intent: "Evaluate one exact numeric-repair database candidate.",
                parentRunID: parentRunID,
                createdAt: now,
                updatedAt: now
            )
            _ = try await FlowRunLedgerCoordinator(
                persistence: workspaceStore
            ).create(FlowRunLedger(
                runID: runID,
                runManifest: manifest,
                stages: []
            ))
        } catch {
            throw .childRunCreationFailed(
                runID: runID,
                reason: String(describing: error)
            )
        }
    }

    private func childEditScope(
        _ parent: XcircuiteDesignEditScope,
        operationID: DesignDatabaseOperationID,
        iterationIndex: Int
    ) throws(XcircuiteDatabaseNumericRepairLoopError)
        -> XcircuiteDesignEditScope {
        do {
            return try XcircuiteDesignEditScope(
                targetMountID: parent.targetMountID,
                databaseID: parent.databaseID,
                baseRevision: parent.baseRevision,
                dependencyRootDigest: parent.dependencyRootDigest,
                semanticGraphDigest: parent.semanticGraphDigest,
                resolutionEvidenceDigest: parent.resolutionEvidenceDigest,
                operationID: operationID,
                budget: parent.budget
            )
        } catch {
            throw .editScopeCreationFailed(
                iterationIndex: iterationIndex,
                reason: String(describing: error)
            )
        }
    }

    private func rebasedProblem(
        _ value: XcircuiteCircuitPlanningProblem,
        runID: String,
        problemID: String
    ) -> XcircuiteCircuitPlanningProblem {
        var result = value
        result.runID = runID
        result.problemID = problemID
        return result
    }

    private func rebasedCandidate(
        _ value: XcircuiteParameterCandidate,
        runID: String,
        problemID: String,
        candidateID: String
    ) -> XcircuiteParameterCandidate {
        var result = value
        result.runID = runID
        result.problemID = problemID
        result.candidateID = candidateID
        return result
    }

    private func finalizeChildRun(
        runID: String,
        stageID: String,
        executorToolID: String,
        artifacts: [FlowArtifactBinding],
        status: FlowRunStatus,
        stageStatus: FlowStageStatus,
        diagnostics: [FlowDiagnostic]
    ) async throws(XcircuiteDatabaseNumericRepairLoopError) {
        do {
            let stage = FlowStageResult(
                stageID: stageID,
                status: stageStatus,
                diagnostics: diagnostics,
                gates: [FlowGateResult(
                    gateID: "\(stageID)-gate",
                    status: stageStatus == .failed ? .failed : .blocked,
                    diagnostics: diagnostics
                )],
                artifacts: artifacts
            )
            let coordinator = FlowRunLedgerCoordinator(
                persistence: workspaceStore
            )
            var ledger = try await coordinator.load(runID: runID)
            guard !ledger.runManifest.status.isTerminal else {
                return
            }
            let producer = try ProducerIdentity(
                kind: .library,
                identifier: "XcircuiteDatabaseNumericRepairLoopRunner",
                version: "1"
            )
            let provenance = try ExecutionProvenance(
                producer: producer,
                inputs: artifacts.map(\.reference),
                startedAt: ledger.runManifest.createdAt,
                completedAt: Date()
            )
            let toolchain = FlowToolchainManifest(
                runID: runID,
                stages: [FlowToolchainStageRecord(
                    stageID: stageID,
                    executorToolID: executorToolID
                )]
            )
            if status == .failed {
                _ = try await coordinator.finalizeFailure(
                    runID: runID,
                    stages: [stage],
                    toolchain: toolchain,
                    provenance: provenance
                )
                return
            }
            if ledger.runManifest.status == .created {
                ledger = try await coordinator.transition(
                    runID: runID,
                    to: .running
                )
            }
            let evidence = try EvidenceManifest.contentAddressed(
                provenance: provenance,
                artifacts: ledger.artifacts.map(\.reference),
                digester: SHA256ContentDigester()
            )
            _ = try await coordinator.finalize(
                runID: runID,
                status: status,
                stages: [stage],
                toolchain: toolchain,
                evidence: evidence,
                artifacts: ledger.artifacts
            )
        } catch {
            throw .childRunFinalizationFailed(
                runID: runID,
                reason: String(describing: error)
            )
        }
    }

    private func iterationRecord(
        _ iteration: XcircuiteDatabaseNumericRepairLoopIteration
    ) -> XcircuiteDatabaseNumericRepairLoopIterationRecord {
        let evidenceArtifact: FlowArtifactBinding?
        let rejectionArtifact: FlowArtifactBinding?
        let runtimeArtifact: FlowArtifactBinding?
        let requestArtifact: FlowArtifactBinding?
        switch iteration.verificationOutcome {
        case .accepted(let accepted):
            evidenceArtifact = accepted.evidenceArtifact
            rejectionArtifact = nil
            runtimeArtifact = accepted.boundRuntimeSpecArtifact
            requestArtifact = accepted.flowRequestArtifact
        case .rejected(let rejection):
            evidenceArtifact = nil
            rejectionArtifact = rejection.rejectionArtifact
            runtimeArtifact = rejection.boundRuntimeSpecArtifact
            requestArtifact = rejection.flowRequestArtifact
        case nil:
            evidenceArtifact = nil
            rejectionArtifact = nil
            runtimeArtifact = nil
            requestArtifact = nil
        }
        return XcircuiteDatabaseNumericRepairLoopIterationRecord(
            iterationIndex: iteration.iterationIndex,
            childRunID: iteration.childRunID,
            childOperationID: iteration.childOperationID,
            sourceCandidateID: iteration.sourceCandidate.candidateID,
            status: iteration.status,
            patchedNetlistArtifact: iteration.candidateResult.patchedNetlistArtifact,
            candidatePlanArtifact: iteration.candidateResult.candidatePlanArtifact,
            mutationPlanArtifact: iteration.candidateResult.mutationArtifacts.mutationPlan,
            commitExecutionArtifact: iteration.candidateResult.mutationArtifacts.commitExecution,
            commitResult: iteration.candidateResult.mutationExecution.commitExecution.commitResult,
            revisionDiffArtifact: iteration.candidateResult.mutationArtifacts.revisionDiff,
            verificationEvidenceArtifact: evidenceArtifact,
            verificationRejectionArtifact: rejectionArtifact,
            verificationRuntimeArtifact: runtimeArtifact,
            verificationRequestArtifact: requestArtifact,
            diagnostics: iteration.diagnostics
        )
    }

    private func persistProjectJSON<Value: Encodable & Sendable>(
        _ value: Value,
        logicalID: String,
        fileName: String,
        parentRunID: String,
        kind: ArtifactKind
    ) async throws(XcircuiteDatabaseNumericRepairLoopError)
        -> FlowArtifactBinding {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            return try await workspaceStore.persistProjectArtifact(
                content: try encoder.encode(value),
                logicalID: logicalID,
                relativePath: try ArtifactRelativePath(segments: [
                    XcircuiteWorkspaceLayout.directoryName,
                    "database-numeric-repair-loops",
                    parentRunID,
                    fileName,
                ]),
                descriptor: ArtifactDescriptor(
                    role: .output,
                    kind: kind,
                    format: .json
                ),
                producer: try ProducerIdentity(
                    kind: .library,
                    identifier: "XcircuiteDatabaseNumericRepairLoopRunner",
                    version: "1"
                ),
                mode: .immutable
            )
        } catch {
            throw .artifactPersistenceFailed(String(describing: error))
        }
    }
}
