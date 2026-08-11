import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel
import Foundation

/// Persists the immutable artifacts that bridge candidate compilation,
/// database commit reconciliation, exact revision diff, and verification.
public struct XcircuiteCandidateMutationExecutionStore: Sendable {
    private let workspaceStore: XcircuiteWorkspaceStore
    private let digester: any ContentDigesting

    public init(
        workspaceStore: XcircuiteWorkspaceStore,
        digester: any ContentDigesting = SHA256ContentDigester()
    ) {
        self.workspaceStore = workspaceStore
        self.digester = digester
    }

    public func persist(
        _ execution: XcircuiteCandidateMutationExecution
    ) async throws(XcircuiteCandidateMutationExecutionStoreError)
        -> XcircuiteCandidateMutationExecutionArtifacts {
        do {
            try validate(execution)
            try await validateRetainedImportStageResult(execution)
            let mutationPlan = try await persist(
                execution.mutationPlan,
                logicalID: "design-mutation-plan",
                directory: "mutation-plans",
                runID: execution.commitExecution.runID,
                kind: .report
            )
            let commitExecution = try await persist(
                execution.commitExecution,
                logicalID: "candidate-commit-execution",
                directory: "commit-executions",
                runID: execution.commitExecution.runID,
                kind: .report
            )
            let revisionDiff: FlowArtifactBinding?
            if let value = execution.revisionDiff {
                revisionDiff = try await persist(
                    value,
                    logicalID: "candidate-design-revision-diff",
                    directory: "revision-diffs",
                    runID: execution.commitExecution.runID,
                    kind: .designDiff
                )
            } else {
                revisionDiff = nil
            }
            let importStageEvidence: FlowArtifactBinding?
            if let retained = execution.importStageResult {
                importStageEvidence = try await persist(
                    retained,
                    logicalID: "candidate-import-stage-evidence",
                    directory: "import-evidence",
                    runID: execution.commitExecution.runID,
                    kind: .evidence
                )
            } else {
                importStageEvidence = nil
            }
            return XcircuiteCandidateMutationExecutionArtifacts(
                mutationPlan: mutationPlan,
                commitExecution: commitExecution,
                revisionDiff: revisionDiff,
                importStageEvidence: importStageEvidence,
                importStageResult: execution.importStageResult?.artifact,
                importStageArtifacts: execution.importStageResult?.result
                    .artifacts ?? []
            )
        } catch let error as XcircuiteCandidateMutationExecutionStoreError {
            throw error
        } catch {
            throw .persistenceFailed(String(describing: error))
        }
    }

    public func persist(
        _ execution: XcircuiteCandidateMutationExecution,
        candidatePlanArtifact: FlowArtifactBinding,
        actor: FlowRunActor
    ) async throws(XcircuiteCandidateMutationExecutionStoreError)
        -> XcircuiteCandidateMutationExecutionArtifacts {
        do {
            guard candidatePlanArtifact.reference.descriptor.format == .json else {
                throw XcircuiteCandidateMutationExecutionStoreError.invalidExecution(
                    "The candidate plan lineage input is not JSON."
                )
            }
            let runID = execution.commitExecution.runID
            let manifest = try await workspaceStore.loadRunManifest(runID: runID)
            guard manifest.artifacts.contains(candidatePlanArtifact) else {
                throw XcircuiteCandidateMutationExecutionStoreError.invalidExecution(
                    "The candidate plan lineage input is not retained by the exact run."
                )
            }
            _ = try await workspaceStore.loadArtifactContent(
                for: candidatePlanArtifact
            )
            let artifacts = try await persist(execution)
            try await appendAction(
                execution: execution,
                candidatePlanArtifact: candidatePlanArtifact,
                artifacts: artifacts,
                actor: actor
            )
            return artifacts
        } catch let error as XcircuiteCandidateMutationExecutionStoreError {
            throw error
        } catch {
            throw .persistenceFailed(String(describing: error))
        }
    }

    private func validate(
        _ execution: XcircuiteCandidateMutationExecution
    ) throws(XcircuiteCandidateMutationExecutionStoreError) {
        let plan = execution.mutationPlan
        let commit = execution.commitExecution
        guard !commit.runID.isEmpty else {
            throw .invalidExecution("The run identity is empty.")
        }
        guard commit.mutationPlanDigest == plan.planDigest else {
            throw .invalidExecution("The commit execution names another mutation plan digest.")
        }
        guard plan.databaseID == commit.editScope.databaseID,
              plan.baseRevision == commit.editScope.baseRevision,
              plan.dependencyRootDigest == commit.editScope.dependencyRootDigest,
              plan.semanticDependencyGraphDigest == commit.editScope.semanticGraphDigest else {
            throw .invalidExecution("The mutation plan does not match the exact edit scope.")
        }
        if let importStageResult = execution.importStageResult {
            guard importStageResult.result.stageID
                    == commit.operationKey.operationID else {
                throw .invalidExecution(
                    "The retained import stage does not match the candidate operation."
                )
            }
        }
        switch commit.commitResult {
        case .committed(let receipt):
            guard let revisionDiff = execution.revisionDiff else {
                throw .invalidExecution(
                    "A committed candidate is missing its exact revision diff."
                )
            }
            guard receipt.operation.databaseID == plan.databaseID,
                  receipt.operation.operationID == commit.editScope.operationID,
                  receipt.requestDigest == commit.requestDigest,
                  receipt.planDigest == plan.planDigest,
                  receipt.baseRevision == plan.baseRevision,
                  receipt.candidateRevision.databaseID == plan.databaseID,
                  receipt.candidateRevision != plan.baseRevision,
                  receipt.designSchemaBundleDigest
                    == plan.designSchemaBundleDigest,
                  receipt.dependencyRootDigest == plan.dependencyRootDigest,
                  receipt.semanticDependencyGraphDigest
                    == plan.semanticDependencyGraphDigest else {
                throw .invalidExecution("The commit receipt does not match the mutation plan.")
            }
            guard revisionDiff.fromRevision == plan.baseRevision,
                  revisionDiff.toRevision == receipt.candidateRevision,
                  revisionDiff.resourceReport.facetComparisonCount
                    <= revisionDiff.resourceReport.maximumFacetComparisonCount else {
                throw .invalidExecution(
                    "The revision diff does not match the committed revision pair."
                )
            }
        case .rejected(let rejection):
            guard execution.revisionDiff == nil else {
                throw .invalidExecution(
                    "A rejected candidate cannot publish a revision diff."
                )
            }
            guard rejection.operation.databaseID == plan.databaseID,
                  rejection.operation.operationID == commit.editScope.operationID,
                  rejection.requestDigest == commit.requestDigest,
                  rejection.planDigest == plan.planDigest else {
                throw .invalidExecution("The commit rejection does not match the mutation plan.")
            }
        case .outcomeUnknown(let unknown):
            guard execution.revisionDiff == nil else {
                throw .invalidExecution(
                    "An unknown candidate outcome cannot publish a revision diff."
                )
            }
            guard unknown.operation.databaseID == plan.databaseID,
                  unknown.operation.operationID == commit.editScope.operationID,
                  unknown.requestDigest == commit.requestDigest else {
                throw .invalidExecution("The unknown commit outcome does not match the mutation plan.")
            }
        }
    }

    private func validateRetainedImportStageResult(
        _ execution: XcircuiteCandidateMutationExecution
    ) async throws(XcircuiteCandidateMutationExecutionStoreError) {
        guard let retained = execution.importStageResult else {
            return
        }
        do {
            let runID = retained.sourceRunID
            let manifest = try await workspaceStore.loadRunManifest(runID: runID)
            guard manifest.status.isTerminal else {
                throw XcircuiteCandidateMutationExecutionStoreError
                    .invalidExecution(
                        "The import source run is not terminal."
                    )
            }
            guard manifest.artifacts.contains(retained.artifact) else {
                throw XcircuiteCandidateMutationExecutionStoreError
                    .invalidExecution(
                        "The import stage result is not retained by the exact run."
                    )
            }
            let content = try await workspaceStore.loadArtifactContent(
                for: retained.artifact
            )
            let decoded = try JSONDecoder().decode(
                FlowStageResult.self,
                from: content
            )
            guard decoded == retained.result else {
                throw XcircuiteCandidateMutationExecutionStoreError
                    .invalidExecution(
                        "The retained import stage payload does not match the executed stage result."
                    )
            }
            var consumedByteCount: UInt64 = 0
            let maximumByteCount = execution.commitExecution.editScope.budget
                .maximumPayloadByteCount
            for artifact in retained.result.artifacts {
                let (nextByteCount, overflow) = consumedByteCount
                    .addingReportingOverflow(artifact.reference.byteCount)
                guard !overflow, nextByteCount <= maximumByteCount else {
                    throw XcircuiteCandidateMutationExecutionStoreError
                        .invalidExecution(
                            "The import stage artifacts exceed the exact edit budget."
                        )
                }
                guard manifest.artifacts.contains(artifact) else {
                    throw XcircuiteCandidateMutationExecutionStoreError
                        .invalidExecution(
                            "An import stage artifact is not retained by the exact run."
                        )
                }
                _ = try await workspaceStore.loadArtifactContent(for: artifact)
                consumedByteCount = nextByteCount
            }
        } catch let error as XcircuiteCandidateMutationExecutionStoreError {
            throw error
        } catch {
            throw .invalidExecution(
                "The retained import stage result cannot be verified: \(String(describing: error))"
            )
        }
    }

    private func persist<Value: Encodable & Sendable>(
        _ value: Value,
        logicalID: String,
        directory: String,
        runID: String,
        kind: ArtifactKind
    ) async throws -> FlowArtifactBinding {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let content = try encoder.encode(value)
        let digest = try digester.digest(data: content, using: .sha256)
        let relativePath = try ArtifactRelativePath(segments: [
            XcircuiteWorkspaceLayout.directoryName,
            "runs",
            runID,
            "database-candidates",
            directory,
            "\(digest.hexadecimalValue).json",
        ])
        return try await workspaceStore.persistArtifact(
            content: content,
            logicalID: logicalID,
            relativePath: relativePath,
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: kind,
                format: .json
            ),
            runID: runID,
            producer: try ProducerIdentity(
                kind: .library,
                identifier: "XcircuiteCandidatePlanExecutor",
                version: "2"
            ),
            mode: .immutable
        )
    }

    private func appendAction(
        execution: XcircuiteCandidateMutationExecution,
        candidatePlanArtifact: FlowArtifactBinding,
        artifacts: XcircuiteCandidateMutationExecutionArtifacts,
        actor: FlowRunActor
    ) async throws {
        let commit = execution.commitExecution
        let status: FlowRunActionStatus
        switch commit.commitResult {
        case .committed:
            status = .succeeded
        case .rejected:
            status = .failed
        case .outcomeUnknown:
            status = .partial
        }
        let actionID = "candidate-database-commit-"
            + artifacts.commitExecution.reference.digest.hexadecimalValue
        let expectedInputs = [candidatePlanArtifact.reference]
            + [artifacts.importStageEvidence?.reference].compactMap { $0 }
        let expectedOutputs = [
            artifacts.mutationPlan.reference,
            artifacts.commitExecution.reference,
        ] + [artifacts.revisionDiff?.reference].compactMap { $0 }
        if let existing = try await candidateAction(
            actionID: actionID,
            runID: commit.runID
        ) {
            try validateAction(
                existing,
                runID: commit.runID,
                actor: actor,
                status: status,
                inputs: expectedInputs,
                outputs: expectedOutputs
            )
            return
        }
        do {
            try await workspaceStore.appendRunAction(
                FlowRunActionRecord(
                    actionID: actionID,
                    runID: commit.runID,
                    actor: actor,
                    actionKind: "planning.execute-database-candidate-plan",
                    status: status,
                    inputs: expectedInputs,
                    outputs: expectedOutputs
                )
            )
        } catch {
            guard let concurrentlyAppended = try await candidateAction(
                actionID: actionID,
                runID: commit.runID
            ) else {
                throw error
            }
            try validateAction(
                concurrentlyAppended,
                runID: commit.runID,
                actor: actor,
                status: status,
                inputs: expectedInputs,
                outputs: expectedOutputs
            )
        }
    }

    private func candidateAction(
        actionID: String,
        runID: String
    ) async throws -> FlowRunActionRecord? {
        try await workspaceStore.loadRunActions(runID: runID).first {
            $0.actionID == actionID
        }
    }

    private func validateAction(
        _ action: FlowRunActionRecord,
        runID: String,
        actor: FlowRunActor,
        status: FlowRunActionStatus,
        inputs: [ArtifactReference],
        outputs: [ArtifactReference]
    ) throws {
        guard action.runID == runID,
              action.actor == actor,
              action.actionKind == "planning.execute-database-candidate-plan",
              action.status == status,
              action.inputs == inputs,
              action.outputs == outputs else {
            throw XcircuiteCandidateMutationExecutionStoreError.invalidExecution(
                "The candidate mutation action identity is already bound to another lineage."
            )
        }
    }
}
