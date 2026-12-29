import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel
import Foundation

/// Evaluates explicit parameter points in request order against one exact base revision.
public struct XcircuiteParameterSweepRunner: XcircuiteParameterSweepRunning {
    private let workspaceStore: XcircuiteWorkspaceStore
    private let digester: any ContentDigesting

    public init(
        workspaceStore: XcircuiteWorkspaceStore,
        digester: any ContentDigesting = SHA256ContentDigester()
    ) {
        self.workspaceStore = workspaceStore
        self.digester = digester
    }

    public func run(
        _ request: XcircuiteParameterSweepRequest,
        using database: any DesignDatabaseHandle
    ) async throws(XcircuiteParameterSweepError) -> XcircuiteParameterSweepResult {
        try validate(request, database: database)
        let lvsTopCell = try requiredLVSTopCell(request.runtimeSpec)
        let operationRegistry: XcircuiteOperationRegistry
        do {
            operationRegistry = try request.runtimeSpec.makeOperationRegistry(
                mutationInputReader: workspaceStore
            )
        } catch {
            throw .runtimeSpecInvalid(String(describing: error))
        }
        let builder = XcircuiteCircuitCandidateBuilder(
            workspaceStore: workspaceStore,
            operationRegistry: operationRegistry
        )
        let base: XcircuiteCircuitCandidateBase
        do {
            base = try await builder.readBase(
                scope: request.editScope,
                source: request.sourceNetlistArtifact,
                using: database
            )
        } catch let error {
            throw .baseRevisionUnavailable(error)
        }
        // Every point is checked before the first child run, so an invalid request
        // leaves no partial sweep behind. Patched content is discarded here to keep
        // memory independent of the number of points.
        for point in request.definition.points {
            _ = try await patch(point, onto: base, with: builder, budget: request.editScope.budget)
        }
        let definitionArtifact = try await persistProjectJSON(
            request.definition,
            logicalID: "parameter-sweep-definition",
            fileName: "definition.json",
            parentRunID: request.runID,
            kind: .request
        )

        var outcomes: [XcircuiteParameterSweepPointOutcome] = []
        outcomes.reserveCapacity(request.definition.points.count)
        var status = XcircuiteParameterSweepStatus.completed
        for (index, point) in request.definition.points.enumerated() {
            guard let circuit = try await patch(
                point,
                onto: base,
                with: builder,
                budget: request.editScope.budget
            ) else {
                outcomes.append(.init(point: point, withoutCandidate: .unchanged))
                continue
            }
            let outcome = try await evaluate(
                circuit,
                at: point,
                index: index,
                request: request,
                lvsTopCell: lvsTopCell,
                builder: builder,
                database: database
            )
            outcomes.append(outcome)
            if outcome.status == .unresolved {
                status = .unresolved
                break
            }
            if outcome.status == .passed,
               request.definition.completionRule == .stopAfterFirstPass {
                status = .stoppedAfterFirstPass
                break
            }
        }
        outcomes += request.definition.points.dropFirst(outcomes.count).map {
            .init(point: $0, withoutCandidate: .notRun)
        }

        let record = XcircuiteParameterSweepRecord(
            status: status,
            request: request,
            definitionArtifact: definitionArtifact,
            outcomes: outcomes
        )
        return XcircuiteParameterSweepResult(
            record: record,
            recordArtifact: try await persistProjectJSON(
                record,
                logicalID: "parameter-sweep-record",
                fileName: "record.json",
                parentRunID: request.runID,
                kind: .report
            )
        )
    }

    private func patch(
        _ point: XcircuiteParameterSweepPoint,
        onto base: XcircuiteCircuitCandidateBase,
        with builder: XcircuiteCircuitCandidateBuilder,
        budget: XcircuiteDesignEditBudget
    ) async throws(XcircuiteParameterSweepError) -> XcircuitePatchedCircuit? {
        do {
            return try await builder.patch(point.assignments, onto: base, budget: budget)
        } catch let error {
            throw .invalidPoint(pointID: point.pointID, error: error)
        }
    }

    private func evaluate(
        _ circuit: XcircuitePatchedCircuit,
        at point: XcircuiteParameterSweepPoint,
        index: Int,
        request: XcircuiteParameterSweepRequest,
        lvsTopCell: String,
        builder: XcircuiteCircuitCandidateBuilder,
        database: any DesignDatabaseHandle
    ) async throws(XcircuiteParameterSweepError) -> XcircuiteParameterSweepPointOutcome {
        let identity = try childIdentity(request: request, point: point, index: index)
        try await createChildRun(
            runID: identity.runID,
            parentRunID: request.runID,
            actor: request.definition.author
        )
        let editScope = try childEditScope(
            request.editScope,
            operationID: identity.operationID,
            pointID: point.pointID
        )
        let candidate: XcircuiteCircuitCandidate
        do {
            candidate = try await builder.commit(
                circuit,
                for: XcircuiteCircuitCandidateRequest(
                    changeID: identity.runID,
                    runID: identity.runID,
                    author: request.definition.author,
                    assignments: point.assignments,
                    editScope: editScope,
                    sourceNetlistArtifact: request.sourceNetlistArtifact,
                    lvsTopCell: lvsTopCell
                ),
                using: database
            )
        } catch let error {
            do {
                try await finalizeChildRun(
                    runID: identity.runID,
                    stageID: "candidate.preparation",
                    executorToolID: "xcircuite-parameter-sweep",
                    artifacts: [],
                    status: .failed,
                    stageStatus: .failed,
                    diagnostics: [FlowDiagnostic(
                        severity: .error,
                        code: "candidate-preparation-failed",
                        message: String(describing: error)
                    )]
                )
            } catch let finalization {
                throw .candidateExecutionAndFinalizationFailed(
                    pointID: point.pointID,
                    error: error,
                    finalization: String(describing: finalization)
                )
            }
            throw .candidateExecutionFailed(pointID: point.pointID, error: error)
        }

        switch candidate.mutationExecution.commitExecution.commitResult {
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
                artifacts: [candidate.mutationArtifacts.commitExecution],
                status: .failed,
                stageStatus: .failed,
                diagnostics: diagnostics
            )
            return XcircuiteParameterSweepPointOutcome(
                point: point,
                status: .commitRejected,
                childOperationID: identity.operationID,
                candidate: candidate,
                verification: nil,
                diagnostics: diagnostics
            )
        case .outcomeUnknown:
            let diagnostics = [FlowDiagnostic(
                severity: .error,
                code: "candidate-commit-outcome-unknown",
                message: "The database did not confirm whether the candidate was committed."
            )]
            try await finalizeChildRun(
                runID: identity.runID,
                stageID: "candidate.commit",
                executorToolID: "design-database-runtime",
                artifacts: [candidate.mutationArtifacts.commitExecution],
                status: .blocked,
                stageStatus: .blocked,
                diagnostics: diagnostics
            )
            return XcircuiteParameterSweepPointOutcome(
                point: point,
                status: .unresolved,
                childOperationID: identity.operationID,
                candidate: candidate,
                verification: nil,
                diagnostics: diagnostics
            )
        case .committed:
            let verification = try await verify(candidate, at: point, request: request)
            switch verification {
            case .accepted(let accepted):
                return XcircuiteParameterSweepPointOutcome(
                    point: point,
                    status: .passed,
                    childOperationID: identity.operationID,
                    candidate: candidate,
                    verification: verification,
                    diagnostics: accepted.dispatchResult.flowResult.stages
                        .flatMap(\.diagnostics)
                )
            case .rejected(let rejection):
                return XcircuiteParameterSweepPointOutcome(
                    point: point,
                    status: .verificationRejected,
                    childOperationID: identity.operationID,
                    candidate: candidate,
                    verification: verification,
                    diagnostics: rejection.stageResults.flatMap(\.diagnostics)
                )
            }
        }
    }

    private func verify(
        _ candidate: XcircuiteCircuitCandidate,
        at point: XcircuiteParameterSweepPoint,
        request: XcircuiteParameterSweepRequest
    ) async throws(XcircuiteParameterSweepError)
        -> XcircuiteCircuitCandidateVerificationOutcome {
        do {
            return try await XcircuiteCircuitCandidateVerifier(
                workspaceStore: workspaceStore
            ).verify(
                XcircuiteCircuitCandidateVerificationRequest(
                    candidate: candidate,
                    runtimeSpec: request.runtimeSpec,
                    workspaceID: request.workspaceID,
                    actor: request.definition.author,
                    maximumArtifactByteCount: request.maximumVerificationArtifactByteCount,
                    allowExistingRun: true
                )
            )
        } catch let error {
            do {
                try await finalizeChildRun(
                    runID: candidate.designChange.runID,
                    stageID: "candidate.verification-dispatch",
                    executorToolID: "xcircuite-flow-runtime",
                    artifacts: [candidate.mutationArtifacts.commitExecution],
                    status: .blocked,
                    stageStatus: .blocked,
                    diagnostics: [FlowDiagnostic(
                        severity: .error,
                        code: "candidate-verification-dispatch-failed",
                        message: String(describing: error)
                    )]
                )
            } catch let finalization {
                throw .verificationAndFinalizationFailed(
                    pointID: point.pointID,
                    error: error,
                    finalization: String(describing: finalization)
                )
            }
            throw .verificationFailed(pointID: point.pointID, error: error)
        }
    }

    private func validate(
        _ request: XcircuiteParameterSweepRequest,
        database: any DesignDatabaseHandle
    ) throws(XcircuiteParameterSweepError) {
        guard !request.definition.points.isEmpty else {
            throw .emptyPointList
        }
        guard request.definition.author.identifier.contains(where: { !$0.isWhitespace }) else {
            throw .emptyAuthorIdentifier
        }
        var pointIDs = Set<String>()
        for (index, point) in request.definition.points.enumerated() {
            guard point.pointID.contains(where: { !$0.isWhitespace }) else {
                throw .emptyPointID(index: index)
            }
            guard pointIDs.insert(point.pointID).inserted else {
                throw .duplicatePointID(point.pointID)
            }
        }
        guard request.maximumVerificationArtifactByteCount > 0 else {
            throw .zeroVerificationArtifactBudget
        }
        guard request.editScope.databaseID == database.databaseID else {
            throw .databaseHandleMismatch
        }
        do {
            try FlowIdentifierValidator().validate(request.runID, kind: .runID)
            try request.runtimeSpec.validate(projectRoot: workspaceStore.projectRoot)
        } catch {
            throw .runtimeSpecInvalid(String(describing: error))
        }
    }

    private func childIdentity(
        request: XcircuiteParameterSweepRequest,
        point: XcircuiteParameterSweepPoint,
        index: Int
    ) throws(XcircuiteParameterSweepError) -> (
        runID: String,
        operationID: DesignDatabaseOperationID
    ) {
        do {
            let content = Data(
                "\(request.runID)|\(request.editScope.operationID.rawValue)|\(index)|\(point.pointID)".utf8
            )
            let digest = try digester.digest(data: content, using: .sha256)
            let token = String(digest.hexadecimalValue.prefix(40))
            let runID = "parameter-point-\(token)-\(index + 1)"
            try FlowIdentifierValidator().validate(runID, kind: .runID)
            return (
                runID: runID,
                operationID: try DesignDatabaseOperationID(
                    rawValue: "parameter-point.\(token).\(index + 1)"
                )
            )
        } catch {
            throw .identityDerivationFailed(
                pointID: point.pointID,
                reason: String(describing: error)
            )
        }
    }

    private func requiredLVSTopCell(
        _ runtimeSpec: XcircuiteFlowRuntimeSpec
    ) throws(XcircuiteParameterSweepError) -> String {
        let matches = runtimeSpec.executors.compactMap { executor -> String? in
            guard case .nativeLVS(let spec) = executor,
                  spec.stageID == "signoff.lvs" else {
                return nil
            }
            return spec.topCell
        }
        guard matches.count == 1, let topCell = matches.first else {
            throw .runtimeSpecInvalid(
                "A parameter sweep requires exactly one signoff.lvs executor."
            )
        }
        return topCell
    }

    private func createChildRun(
        runID: String,
        parentRunID: String,
        actor: FlowRunActor
    ) async throws(XcircuiteParameterSweepError) {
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
                intent: "Evaluate one requested parameter point.",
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
        pointID: String
    ) throws(XcircuiteParameterSweepError)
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
            throw .identityDerivationFailed(
                pointID: pointID,
                reason: String(describing: error)
            )
        }
    }

    private func finalizeChildRun(
        runID: String,
        stageID: String,
        executorToolID: String,
        artifacts: [FlowArtifactBinding],
        status: FlowRunStatus,
        stageStatus: FlowStageStatus,
        diagnostics: [FlowDiagnostic]
    ) async throws(XcircuiteParameterSweepError) {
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
                identifier: "XcircuiteParameterSweepRunner",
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

    private func persistProjectJSON<Value: Encodable & Sendable>(
        _ value: Value,
        logicalID: String,
        fileName: String,
        parentRunID: String,
        kind: ArtifactKind
    ) async throws(XcircuiteParameterSweepError)
        -> FlowArtifactBinding {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            return try await workspaceStore.persistProjectArtifact(
                content: try encoder.encode(value),
                logicalID: logicalID,
                relativePath: try ArtifactRelativePath(segments: [
                    XcircuiteWorkspaceLayout.directoryName,
                    "parameter-sweeps",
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
                    identifier: "XcircuiteParameterSweepRunner",
                    version: "1"
                ),
                mode: .immutable
            )
        } catch {
            throw .artifactPersistenceFailed(String(describing: error))
        }
    }
}
