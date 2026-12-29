import CircuitDesignDatabaseRuntimeAdapter
import CircuitDesignDatabaseSchema
import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel
import Foundation

/// Turns exact parameter assignments into one committed circuit candidate.
public struct XcircuiteCircuitCandidateBuilder: Sendable {
    private let workspaceStore: XcircuiteWorkspaceStore
    private let operationRegistry: XcircuiteOperationRegistry
    private let netlistPatcher: any XcircuiteSPICENumericParameterPatching
    private let structuralProjector: any XcircuiteSPICEStructuralTopCellProjecting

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
    }

    /// Reads the base circuit and its source netlist once for any number of candidates.
    func readBase(
        scope: XcircuiteDesignEditScope,
        source: FlowArtifactBinding,
        using database: any DesignDatabaseHandle
    ) async throws(XcircuiteCircuitCandidateError) -> XcircuiteCircuitCandidateBase {
        guard scope.databaseID == database.databaseID else {
            throw .databaseHandleMismatch
        }
        let state = try await Self.readBaseState(
            scope: scope,
            source: source,
            database: database
        )
        let content: Data
        do {
            content = try await workspaceStore.verifiedData(for: source)
        } catch {
            throw .sourceReadFailed(String(describing: error))
        }
        try enforceBudget(
            content,
            kind: "source-netlist",
            maximum: scope.budget.maximumPayloadByteCount
        )
        return XcircuiteCircuitCandidateBase(
            state: state,
            netlistContent: content,
            fileName: sourceFileName(source)
        )
    }

    /// Applies `assignments` to `base` in memory.
    ///
    /// - Returns: The patched circuit, or `nil` when every value equals the base value.
    /// - Throws: An error when a target is unknown, repeated, or not numeric.
    func patch(
        _ assignments: [XcircuiteParameterAssignment],
        onto base: XcircuiteCircuitCandidateBase,
        budget: XcircuiteDesignEditBudget
    ) async throws(XcircuiteCircuitCandidateError) -> XcircuitePatchedCircuit? {
        let primitiveCount = UInt64(assignments.count)
        guard primitiveCount <= budget.maximumPrimitiveMutationCount else {
            throw .primitiveMutationBudgetExceeded(
                maximum: budget.maximumPrimitiveMutationCount,
                actual: primitiveCount
            )
        }
        let content: Data
        do {
            content = try await netlistPatcher.patch(
                source: base.netlistContent,
                assignments: assignments,
                fileName: base.fileName
            )
        } catch let error {
            throw .netlistPatchFailed(error)
        }
        try enforceBudget(
            content,
            kind: "candidate-netlist",
            maximum: budget.maximumPayloadByteCount
        )
        guard !base.matches(assignments) else {
            return nil
        }
        let source: ArtifactReference
        do {
            source = ArtifactReference(
                id: try ArtifactID(
                    digest: try SHA256ContentDigester().digest(data: content, using: .sha256),
                    byteCount: UInt64(content.count)
                ),
                descriptor: Self.netlistDescriptor
            )
        } catch {
            throw .circuitEncodingFailed(String(describing: error))
        }
        do {
            return XcircuitePatchedCircuit(
                state: try CircuitDatabaseParameterPatchApplier().apply(
                    assignments.map {
                        CircuitDatabaseNumericParameterPatch(
                            instanceName: $0.target.instanceName,
                            parameterName: $0.target.parameterName,
                            value: $0.value
                        )
                    },
                    to: base.state,
                    sourceArtifact: source
                ),
                netlistContent: content
            )
        } catch let error {
            throw .circuitPatchFailed(error)
        }
    }

    /// Records `circuit` as a design change and commits it as a candidate revision.
    func commit(
        _ circuit: XcircuitePatchedCircuit,
        for request: XcircuiteCircuitCandidateRequest,
        using database: any DesignDatabaseHandle
    ) async throws(XcircuiteCircuitCandidateError) -> XcircuiteCircuitCandidate {
        let maximumByteCount = request.editScope.budget.maximumPayloadByteCount
        let netlistArtifact = try await persist(
            circuit.netlistContent,
            logicalID: "circuit-candidate-netlist",
            fileName: "netlist.spice",
            descriptor: Self.netlistDescriptor,
            request: request
        )
        guard netlistArtifact.reference == circuit.state.sourceArtifact else {
            throw .sourceArtifactMismatch
        }
        let schematicContent: Data
        do {
            schematicContent = try await structuralProjector.project(
                source: circuit.netlistContent,
                topCell: request.lvsTopCell,
                fileName: sourceFileName(request.sourceNetlistArtifact)
            )
        } catch let error {
            throw .structuralProjectionFailed(error)
        }
        try enforceBudget(
            schematicContent,
            kind: "lvs-schematic-netlist",
            maximum: maximumByteCount
        )
        let schematicArtifact = try await persist(
            schematicContent,
            logicalID: "circuit-candidate-lvs-schematic-netlist",
            fileName: "lvs-schematic.spice",
            descriptor: Self.netlistDescriptor,
            request: request
        )
        let projectionArtifact = try await persistJSON(
            XcircuiteSPICEStructuralTopCellProjectionRecord(
                topCell: request.lvsTopCell,
                sourceArtifact: netlistArtifact.reference,
                projectedArtifact: schematicArtifact.reference
            ),
            logicalID: "circuit-candidate-lvs-schematic-projection",
            fileName: "lvs-schematic-projection.json",
            role: .output,
            kind: .evidence,
            request: request
        )
        let mutationInput: Data
        do {
            mutationInput = try CircuitDatabaseCanonicalCodec.encode(circuit.state)
        } catch {
            throw .circuitEncodingFailed(String(describing: error))
        }
        try enforceBudget(
            mutationInput,
            kind: "circuit-mutation-input",
            maximum: maximumByteCount
        )
        let operationKey = try circuitOperationKey()
        guard let registration = operationRegistry.mutationRegistration(
            for: operationKey
        ), operationRegistry.isCandidateMutationExecutable(operationKey) else {
            throw .operationUnavailable(operationKey)
        }
        let mutationInputArtifact = try await persist(
            mutationInput,
            logicalID: "circuit-candidate-mutation-input",
            fileName: "mutation-input.json",
            descriptor: ArtifactDescriptor(role: .input, kind: .input, format: .json),
            request: request
        )
        let designChange = XcircuiteDesignChange(
            changeID: request.changeID,
            runID: request.runID,
            author: request.author,
            basis: [netlistArtifact, schematicArtifact, projectionArtifact],
            mutationInputArtifact: mutationInputArtifact,
            editScope: request.editScope,
            operationKey: operationKey,
            handlerVersion: registration.registration.handlerVersion,
            inputSchemaID: registration.inputSchemaID,
            verificationRequirements: registration.requiredVerification
        )
        let designChangeArtifact: FlowArtifactBinding
        do {
            designChangeArtifact = try await XcircuiteDesignChangeArtifactStore(
                workspaceStore: workspaceStore,
                operationRegistry: operationRegistry
            ).persist(designChange)
        } catch {
            throw .designChangePersistenceFailed(String(describing: error))
        }
        let execution: XcircuiteCandidateMutationExecution
        do {
            execution = try await XcircuiteDesignChangeExecutor(
                operationRegistry: operationRegistry
            ).execute(designChange, using: database)
        } catch let error {
            throw .designChangeExecutionFailed(error)
        }
        let executionArtifacts: XcircuiteCandidateMutationExecutionArtifacts
        do {
            executionArtifacts = try await XcircuiteCandidateMutationExecutionStore(
                workspaceStore: workspaceStore
            ).persist(
                execution,
                designChangeArtifact: designChangeArtifact,
                actor: request.author
            )
        } catch {
            throw .executionPersistenceFailed(String(describing: error))
        }
        return XcircuiteCircuitCandidate(
            state: circuit.state,
            netlistArtifact: netlistArtifact,
            lvsSchematicNetlistArtifact: schematicArtifact,
            lvsSchematicProjectionArtifact: projectionArtifact,
            lvsTopCell: request.lvsTopCell,
            designChange: designChange,
            designChangeArtifact: designChangeArtifact,
            mutationExecution: execution,
            mutationArtifacts: executionArtifacts
        )
    }

    private static let netlistDescriptor = ArtifactDescriptor(
        role: .input,
        kind: .netlist,
        format: .spice
    )

    private static func readBaseState(
        scope: XcircuiteDesignEditScope,
        source: FlowArtifactBinding,
        database: any DesignDatabaseHandle
    ) async throws(XcircuiteCircuitCandidateError)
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

    private func persistJSON<Value: Encodable & Sendable>(
        _ value: Value,
        logicalID: String,
        fileName: String,
        role: ArtifactRole,
        kind: ArtifactKind,
        request: XcircuiteCircuitCandidateRequest
    ) async throws(XcircuiteCircuitCandidateError)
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
        request: XcircuiteCircuitCandidateRequest
    ) async throws(XcircuiteCircuitCandidateError)
        -> FlowArtifactBinding {
        do {
            return try await workspaceStore.persistArtifact(
                content: data,
                logicalID: logicalID,
                relativePath: try ArtifactRelativePath(segments: [
                    XcircuiteWorkspaceLayout.directoryName,
                    "runs",
                    request.runID,
                    "circuit-candidate",
                    fileName,
                ]),
                descriptor: descriptor,
                runID: request.runID,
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
    ) throws(XcircuiteCircuitCandidateError) {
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
        throws(XcircuiteCircuitCandidateError)
        -> XcircuiteOperationKey {
        do {
            return XcircuiteCanonicalMutationRegistrations.operationKey(
                for: try CircuitDatabaseFacet.structural.designFacetID
            )
        } catch {
            throw .operationKeyDerivationFailed(String(describing: error))
        }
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
