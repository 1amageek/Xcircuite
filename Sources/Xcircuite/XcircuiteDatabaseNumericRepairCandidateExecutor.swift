import CircuiteFoundation
import CircuitDesignDatabaseRuntimeAdapter
import CircuitDesignDatabaseSchema
import DesignDatabaseCore
import DesignFlowKernel
import Foundation

public struct XcircuiteDatabaseNumericRepairCandidateExecutor: Sendable {
    private let workspaceStore: XcircuiteWorkspaceStore
    private let operationRegistry: XcircuiteOperationRegistry
    private let netlistPatcher: any XcircuiteSPICENumericParameterPatching
    private let structuralProjector:
        any XcircuiteSPICEStructuralTopCellProjecting
    private let candidateExecutor: XcircuiteCandidatePlanExecutor

    public init(
        workspaceStore: XcircuiteWorkspaceStore,
        operationRegistry: XcircuiteOperationRegistry,
        netlistPatcher: any XcircuiteSPICENumericParameterPatching
            = XcircuiteSPICENumericParameterPatcher(),
        structuralProjector: any XcircuiteSPICEStructuralTopCellProjecting
            = XcircuiteSPICEStructuralTopCellProjector()
    ) {
        self.workspaceStore = workspaceStore
        self.operationRegistry = operationRegistry
        self.netlistPatcher = netlistPatcher
        self.structuralProjector = structuralProjector
        self.candidateExecutor = XcircuiteCandidatePlanExecutor(
            operationRegistry: operationRegistry
        )
    }

    public func execute(
        _ request: XcircuiteDatabaseNumericRepairCandidateRequest,
        using database: any DesignDatabaseHandle
    ) async throws(XcircuiteDatabaseNumericRepairCandidateError)
        -> XcircuiteDatabaseNumericRepairCandidateResult {
        try validate(request, database: database)
        let baseState = try await Self.readBaseState(
            scope: request.editScope,
            source: request.sourceNetlistArtifact,
            database: database
        )
        let sourceData: Data
        do {
            sourceData = try await workspaceStore.verifiedData(
                for: request.sourceNetlistArtifact
            )
        } catch {
            throw .sourceReadFailed(String(describing: error))
        }
        try enforceBudget(
            sourceData,
            kind: "source-netlist",
            maximum: request.editScope.budget.maximumPayloadByteCount
        )

        let patchedNetlist: XcircuiteSPICENumericParameterPatchResult
        do {
            patchedNetlist = try await netlistPatcher.patch(
                source: sourceData,
                assignments: request.parameterCandidate.assignments,
                fileName: sourceFileName(request.sourceNetlistArtifact)
            )
        } catch let error {
            throw .netlistPatchFailed(error)
        }
        try enforceBudget(
            patchedNetlist.content,
            kind: "patched-netlist",
            maximum: request.editScope.budget.maximumPayloadByteCount
        )
        let patchedNetlistArtifact = try await persist(
            patchedNetlist.content,
            logicalID: "numeric-repair-patched-netlist",
            fileName: "patched-netlist.spice",
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .netlist,
                format: .spice
            ),
            request: request
        )
        let lvsSchematicContent: Data
        do {
            lvsSchematicContent = try await structuralProjector.project(
                source: patchedNetlist.content,
                topCell: request.lvsTopCell,
                fileName: sourceFileName(request.sourceNetlistArtifact)
            )
        } catch let error {
            throw .structuralProjectionFailed(error)
        }
        try enforceBudget(
            lvsSchematicContent,
            kind: "lvs-schematic-netlist",
            maximum: request.editScope.budget.maximumPayloadByteCount
        )
        let lvsSchematicNetlistArtifact = try await persist(
            lvsSchematicContent,
            logicalID: "numeric-repair-lvs-schematic-netlist",
            fileName: "lvs-schematic.spice",
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .netlist,
                format: .spice
            ),
            request: request
        )
        let lvsSchematicProjectionArtifact = try await persistJSON(
            XcircuiteSPICEStructuralTopCellProjectionRecord(
                topCell: request.lvsTopCell,
                sourceArtifact: patchedNetlistArtifact.reference,
                projectedArtifact: lvsSchematicNetlistArtifact.reference
            ),
            logicalID: "numeric-repair-lvs-schematic-projection",
            fileName: "lvs-schematic-projection.json",
            role: .output,
            kind: .evidence,
            request: request
        )

        var domainPatches: [CircuitDatabaseNumericParameterPatch] = []
        domainPatches.reserveCapacity(request.parameterCandidate.assignments.count)
        for assignment in request.parameterCandidate.assignments {
            guard let target = assignment.target else {
                throw .netlistPatchFailed(
                    .missingExactTarget(assignmentName: assignment.name)
                )
            }
            domainPatches.append(CircuitDatabaseNumericParameterPatch(
                instanceName: target.instanceName,
                parameterName: target.parameterName,
                value: assignment.value
            ))
        }
        let patchedState: CircuitDatabaseState
        do {
            patchedState = try CircuitDatabaseParameterPatchApplier().apply(
                domainPatches,
                to: baseState,
                sourceArtifact: patchedNetlistArtifact.reference
            )
        } catch let error {
            throw .circuitPatchFailed(error)
        }
        let canonicalData: Data
        do {
            canonicalData = try CircuitDatabaseCanonicalCodec.encode(
                patchedState
            )
        } catch {
            throw .circuitEncodingFailed(String(describing: error))
        }
        try enforceBudget(
            canonicalData,
            kind: "canonical-circuit-mutation-input",
            maximum: request.editScope.budget.maximumPayloadByteCount
        )

        let operationKey = try circuitOperationKey()
        guard let registration = operationRegistry.mutationRegistration(
            for: operationKey
        ), operationRegistry.isCandidateMutationExecutable(operationKey) else {
            throw .operationUnavailable(operationKey)
        }
        let mutationInputArtifact = try await persist(
            canonicalData,
            logicalID: "numeric-repair-circuit-mutation-input",
            fileName: "circuit-mutation-input.json",
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .input,
                format: .json
            ),
            request: request
        )
        let candidateArtifact = try await persistJSON(
            request.parameterCandidate,
            logicalID: "numeric-repair-selected-parameter-candidate",
            fileName: "selected-parameter-candidate.json",
            role: .output,
            kind: .report,
            request: request
        )
        let proposedProblem = try await proposedPlanningProblem(
            request: request,
            operationKey: operationKey,
            inputSchemaID: registration.inputSchemaID,
            mutationInputArtifact: mutationInputArtifact,
            candidateArtifact: candidateArtifact,
            patchedNetlistArtifact: patchedNetlistArtifact,
            lvsSchematicNetlistArtifact: lvsSchematicNetlistArtifact,
            lvsSchematicProjectionArtifact: lvsSchematicProjectionArtifact
        )
        let planningProblemArtifact = try await persistJSON(
            proposedProblem,
            logicalID: "numeric-repair-database-planning-problem",
            fileName: "planning-problem.json",
            role: .output,
            kind: .request,
            request: request
        )
        let actionMatches = proposedProblem.candidateActions.filter {
            XcircuiteOperationKey(
                domainID: $0.domainID,
                operationID: $0.operationID
            ) == operationKey
                && $0.requiredInputRefs.contains(
                    mutationInputReferenceID(request.iterationIndex)
                )
        }
        guard actionMatches.count == 1, let action = actionMatches.first else {
            throw .candidateActionUnavailable(operationKey)
        }

        let candidatePlan: XcircuiteCandidatePlan
        do {
            candidatePlan = try XcircuiteRegisteredCandidatePlanBuilder(
                operationRegistry: operationRegistry
            ).build(
                XcircuiteRegisteredCandidatePlanBuildRequest(
                    planID: planID(request),
                    planningProblem: proposedProblem,
                    planningProblemArtifact: planningProblemArtifact,
                    selectedActionID: action.actionID,
                    mutationInputArtifact: mutationInputArtifact,
                    editScope: request.editScope
                )
            )
        } catch {
            throw .candidatePlanBuildFailed(String(describing: error))
        }
        let candidatePlanArtifact: FlowArtifactBinding
        do {
            candidatePlanArtifact = try await XcircuiteCandidatePlanArtifactStore(
                workspaceStore: workspaceStore,
                operationRegistry: operationRegistry
            ).persist(candidatePlan)
        } catch {
            throw .candidatePlanPersistenceFailed(String(describing: error))
        }
        let execution: XcircuiteCandidateMutationExecution
        do {
            execution = try await candidateExecutor.execute(
                candidatePlan,
                using: database
            )
        } catch {
            throw .candidateExecutionFailed(String(describing: error))
        }
        let executionArtifacts: XcircuiteCandidateMutationExecutionArtifacts
        do {
            executionArtifacts = try await XcircuiteCandidateMutationExecutionStore(
                workspaceStore: workspaceStore
            ).persist(
                execution,
                candidatePlanArtifact: candidatePlanArtifact,
                actor: request.actor
            )
        } catch {
            throw .executionPersistenceFailed(String(describing: error))
        }
        return XcircuiteDatabaseNumericRepairCandidateResult(
            patchedState: patchedState,
            parameterCandidateArtifact: candidateArtifact,
            patchedNetlistArtifact: patchedNetlistArtifact,
            lvsSchematicNetlistArtifact: lvsSchematicNetlistArtifact,
            lvsSchematicProjectionArtifact: lvsSchematicProjectionArtifact,
            lvsTopCell: request.lvsTopCell,
            mutationInputArtifact: mutationInputArtifact,
            planningProblemArtifact: planningProblemArtifact,
            candidatePlan: candidatePlan,
            candidatePlanArtifact: candidatePlanArtifact,
            mutationExecution: execution,
            mutationArtifacts: executionArtifacts
        )
    }

    private func validate(
        _ request: XcircuiteDatabaseNumericRepairCandidateRequest,
        database: any DesignDatabaseHandle
    ) throws(XcircuiteDatabaseNumericRepairCandidateError) {
        guard request.iterationIndex >= 0 else {
            throw .invalidIterationIndex(request.iterationIndex)
        }
        guard request.parameterCandidate.runID == request.planningProblem.runID else {
            throw .runIDMismatch(
                expected: request.planningProblem.runID,
                actual: request.parameterCandidate.runID
            )
        }
        guard request.editScope.databaseID == database.databaseID else {
            throw .databaseHandleMismatch
        }
        let primitiveCount = UInt64(request.parameterCandidate.assignments.count)
        guard primitiveCount
                <= request.editScope.budget.maximumPrimitiveMutationCount else {
            throw .primitiveMutationBudgetExceeded(
                maximum: request.editScope.budget.maximumPrimitiveMutationCount,
                actual: primitiveCount
            )
        }
        for assignment in request.parameterCandidate.assignments
            where assignment.target == nil {
            throw .netlistPatchFailed(
                .missingExactTarget(assignmentName: assignment.name)
            )
        }
    }

    static func readBaseState(
        scope: XcircuiteDesignEditScope,
        source: FlowArtifactBinding,
        database: any DesignDatabaseHandle
    ) async throws(XcircuiteDatabaseNumericRepairCandidateError)
        -> CircuitDatabaseState {
        let snapshot: any DesignReadSnapshot
        do {
            snapshot = try await database.openSnapshot(at: scope.baseRevision)
        } catch {
            throw .snapshotOpenFailed(String(describing: error))
        }
        let maximumPageCount = max(
            1,
            min(
                4_096,
                Int(
                    min(
                        scope.budget.maximumValidationWorkUnitCount,
                        UInt64(Int.max)
                    )
                )
            )
        )
        let state: CircuitDatabaseState?
        do {
            state = try await CircuitDesignDatabaseSnapshotReader()
                .readCircuit(
                    from: snapshot,
                    budget: try CircuitDatabaseReadBudget(
                        maximumPageCount: maximumPageCount,
                        pageFetchLimit: min(64, maximumPageCount)
                    )
                )
        } catch {
            let termination = await snapshot.close()
            guard termination == .closed else {
                throw .snapshotReadAndCloseFailed(
                    read: String(describing: error),
                    close: termination
                )
            }
            throw .snapshotReadFailed(String(describing: error))
        }
        let termination = await snapshot.close()
        guard termination == .closed else {
            throw .snapshotCloseFailed(termination)
        }
        guard let state else {
            throw .baseCircuitUnavailable
        }
        guard state.sourceArtifact == source.reference else {
            throw .sourceArtifactMismatch
        }
        return state
    }

    private func proposedPlanningProblem(
        request: XcircuiteDatabaseNumericRepairCandidateRequest,
        operationKey: XcircuiteOperationKey,
        inputSchemaID: String,
        mutationInputArtifact: FlowArtifactBinding,
        candidateArtifact: FlowArtifactBinding,
        patchedNetlistArtifact: FlowArtifactBinding,
        lvsSchematicNetlistArtifact: FlowArtifactBinding,
        lvsSchematicProjectionArtifact: FlowArtifactBinding
    ) async throws(XcircuiteDatabaseNumericRepairCandidateError)
        -> XcircuiteCircuitPlanningProblem {
        let mutationRefID = mutationInputReferenceID(request.iterationIndex)
        let candidateRefID = "numeric-repair-candidate-\(request.iterationIndex)"
        let netlistRefID = "numeric-repair-patched-netlist-\(request.iterationIndex)"
        let lvsSchematicRefID =
            "numeric-repair-lvs-schematic-\(request.iterationIndex)"
        let projectionRefID =
            "numeric-repair-lvs-projection-\(request.iterationIndex)"
        var problem = request.planningProblem
        problem.problemID = "\(problem.problemID)-database-iteration-\(request.iterationIndex)"
        problem.sourceRefs.append(contentsOf: [
            planningReference(
                id: mutationRefID,
                kind: inputSchemaID,
                artifact: mutationInputArtifact
            ),
            planningReference(
                id: candidateRefID,
                kind: "numeric-parameter-candidate",
                artifact: candidateArtifact
            ),
            planningReference(
                id: netlistRefID,
                kind: "patched-spice-netlist",
                artifact: patchedNetlistArtifact
            ),
            planningReference(
                id: lvsSchematicRefID,
                kind: "candidate-lvs-schematic-netlist",
                artifact: lvsSchematicNetlistArtifact
            ),
            planningReference(
                id: projectionRefID,
                kind: "candidate-lvs-schematic-projection",
                artifact: lvsSchematicProjectionArtifact
            ),
        ])
        problem.objectives.append(
            XcircuitePlanningObjective(
                objectiveID: "numeric-repair-database-iteration-\(request.iterationIndex)",
                kind: "apply",
                domain: "circuit",
                priority: "error",
                sourceRefIDs: [
                    mutationRefID,
                    candidateRefID,
                    netlistRefID,
                    lvsSchematicRefID,
                    projectionRefID,
                ],
                target: "exact-circuit-candidate",
                description: "Apply the selected numeric candidate to one exact circuit revision."
            )
        )
        do {
            let proposed = try await XcircuiteCandidateActionProposer(
                operationRegistry: operationRegistry
            ).attachExecutableActions(
                to: XcircuitePlanningProblemDraft(problem: problem)
            )
            guard proposed.candidateActions.contains(where: {
                XcircuiteOperationKey(
                    domainID: $0.domainID,
                    operationID: $0.operationID
                ) == operationKey
            }) else {
                throw XcircuiteDatabaseNumericRepairCandidateError
                    .candidateActionUnavailable(operationKey)
            }
            return proposed
        } catch let error as XcircuiteDatabaseNumericRepairCandidateError {
            throw error
        } catch {
            throw .actionProposalFailed(String(describing: error))
        }
    }

    private func planningReference(
        id: String,
        kind: String,
        artifact: FlowArtifactBinding
    ) -> XcircuitePlanningReference {
        XcircuitePlanningReference(
            refID: id,
            kind: kind,
            path: artifact.path,
            artifactID: artifact.reference.id.description
        )
    }

    private func persistJSON<Value: Encodable & Sendable>(
        _ value: Value,
        logicalID: String,
        fileName: String,
        role: ArtifactRole,
        kind: ArtifactKind,
        request: XcircuiteDatabaseNumericRepairCandidateRequest
    ) async throws(XcircuiteDatabaseNumericRepairCandidateError)
        -> FlowArtifactBinding {
        let data: Data
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            data = try encoder.encode(value)
        } catch {
            throw .artifactPersistenceFailed(String(describing: error))
        }
        return try await persist(
            data,
            logicalID: logicalID,
            fileName: fileName,
            descriptor: ArtifactDescriptor(
                role: role,
                kind: kind,
                format: .json
            ),
            request: request
        )
    }

    private func persist(
        _ data: Data,
        logicalID: String,
        fileName: String,
        descriptor: ArtifactDescriptor,
        request: XcircuiteDatabaseNumericRepairCandidateRequest
    ) async throws(XcircuiteDatabaseNumericRepairCandidateError)
        -> FlowArtifactBinding {
        do {
            return try await workspaceStore.persistArtifact(
                content: data,
                logicalID: logicalID,
                relativePath: try ArtifactRelativePath(segments: [
                    XcircuiteWorkspaceLayout.directoryName,
                    "runs",
                    request.planningProblem.runID,
                    "database-candidates",
                    "numeric-repair",
                    "iteration-\(request.iterationIndex)",
                    fileName,
                ]),
                descriptor: descriptor,
                runID: request.planningProblem.runID,
                producer: nil,
                mode: .immutable
            )
        } catch {
            throw .artifactPersistenceFailed(String(describing: error))
        }
    }

    private func enforceBudget(
        _ data: Data,
        kind: String,
        maximum: UInt64
    ) throws(XcircuiteDatabaseNumericRepairCandidateError) {
        let actual = UInt64(data.count)
        guard actual <= maximum else {
            throw .artifactBudgetExceeded(
                kind: kind,
                maximum: maximum,
                actual: actual
            )
        }
    }

    private func circuitOperationKey()
        throws(XcircuiteDatabaseNumericRepairCandidateError)
        -> XcircuiteOperationKey {
        do {
            return XcircuiteCanonicalMutationRegistrations.operationKey(
                for: try CircuitDatabaseFacet.structural.designFacetID
            )
        } catch {
            throw .actionProposalFailed(String(describing: error))
        }
    }

    private func mutationInputReferenceID(_ iterationIndex: Int) -> String {
        "numeric-repair-mutation-input-\(iterationIndex)"
    }

    private func planID(
        _ request: XcircuiteDatabaseNumericRepairCandidateRequest
    ) -> String {
        "\(request.planningProblem.runID)-numeric-repair-\(request.iterationIndex)-\(request.parameterCandidate.candidateID)"
    }

    private func sourceFileName(_ binding: FlowArtifactBinding) -> String? {
        switch binding.availability {
        case .local(_, _, let path):
            return path.segments.last
        case .service:
            return nil
        }
    }
}
