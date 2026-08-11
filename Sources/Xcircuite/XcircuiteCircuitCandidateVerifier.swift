import CircuiteFoundation
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import LVSEngine

public struct XcircuiteCircuitCandidateVerifier:
    XcircuiteCircuitCandidateVerifying
{
    private static let simulationStageID = "simulation.core-spice"
    private static let lvsStageID = "signoff.lvs"

    private let workspaceStore: XcircuiteWorkspaceStore

    public init(workspaceStore: XcircuiteWorkspaceStore) {
        self.workspaceStore = workspaceStore
    }

    public func verify(
        _ request: XcircuiteCircuitCandidateVerificationRequest
    ) async throws(XcircuiteCircuitCandidateVerificationError)
        -> XcircuiteCircuitCandidateVerificationOutcome {
        guard request.maximumArtifactByteCount > 0 else {
            throw .zeroArtifactBudget
        }
        guard case .committed = request.candidate.mutationExecution
                .commitExecution.commitResult else {
            throw .candidateNotCommitted
        }
        let requirements = try flowRequirements(request)
        let boundRuntimeSpec = try bindCandidateNetlists(
            simulationNetlist: request.candidate.patchedNetlistArtifact,
            lvsSchematicNetlist: request.candidate.lvsSchematicNetlistArtifact,
            lvsTopCell: request.candidate.lvsTopCell,
            to: request.runtimeSpec,
            requirements: requirements
        )
        do {
            try boundRuntimeSpec.validate(projectRoot: workspaceStore.projectRoot)
        } catch {
            throw .runtimeSpecInvalid(String(describing: error))
        }
        let runtimeSpecArtifact = try await persistJSON(
            boundRuntimeSpec,
            logicalID: "numeric-repair-candidate-verification-runtime",
            fileName: "bound-runtime.json",
            runID: request.candidate.candidatePlan.runID,
            kind: .input
        )
        let stageInputs = try await buildStageInputs(
            request: request,
            runtimeSpec: boundRuntimeSpec,
            requirements: requirements
        )
        let flowRequest = FlowOperationRequest(
            workspaceID: request.workspaceID,
            runID: request.candidate.candidatePlan.runID,
            intent: "Verify the exact numeric-repair circuit candidate revision.",
            actor: request.actor,
            stages: stageInputs.map {
                FlowStageDefinition(
                    stageID: $0.stageID,
                    displayName: "Circuit candidate verification: \($0.stageID)"
                )
            },
            stageInputs: stageInputs.map(\.flowStageInputBinding),
            allowExistingRun: request.allowExistingRun
        )
        let flowRequestArtifact = try await persistJSON(
            flowRequest,
            logicalID: "numeric-repair-candidate-verification-request",
            fileName: "flow-request.json",
            runID: request.candidate.candidatePlan.runID,
            kind: .request
        )
        let runtime: XcircuiteFlowRuntime
        do {
            runtime = try await boundRuntimeSpec.makeRuntime(
                projectRoot: workspaceStore.projectRoot
            )
        } catch {
            throw .runtimeCreationFailed(String(describing: error))
        }
        let dispatcher: XcircuiteVerificationDispatcher
        do {
            dispatcher = try XcircuiteVerificationDispatcher(
                runner: runtime,
                artifactReader: workspaceStore
            )
        } catch {
            throw .dispatcherCreationFailed(String(describing: error))
        }
        let dispatched: XcircuiteVerificationDispatchResult
        do {
            dispatched = try await dispatcher.dispatch(
                XcircuiteVerificationDispatchRequest(
                commitExecution: request.candidate.mutationExecution.commitExecution,
                commitExecutionArtifact: request.candidate.mutationArtifacts.commitExecution,
                stageInputs: stageInputs,
                flowRequest: flowRequest,
                maximumArtifactByteCount: request.maximumArtifactByteCount
                )
            )
        } catch let error {
            if case .flowRunDidNotSucceed(let status) = error {
                return try await rejectedOutcome(
                    error: error,
                    status: status,
                    request: request,
                    boundRuntimeSpec: boundRuntimeSpec,
                    runtimeSpecArtifact: runtimeSpecArtifact,
                    flowRequest: flowRequest,
                    flowRequestArtifact: flowRequestArtifact
                )
            }
            throw .dispatchFailed(error)
        }
        let evidenceArtifact: FlowArtifactBinding
        do {
            evidenceArtifact = try await XcircuiteVerificationEvidenceStore(
                workspaceStore: workspaceStore
            ).persist(
                dispatched.evidenceBinding,
                commitExecutionArtifact: request.candidate.mutationArtifacts
                    .commitExecution
            )
        } catch let error {
            throw .evidencePersistenceFailed(error)
        }
        return .accepted(XcircuiteCircuitCandidateVerificationResult(
            boundRuntimeSpec: boundRuntimeSpec,
            boundRuntimeSpecArtifact: runtimeSpecArtifact,
            flowRequest: flowRequest,
            flowRequestArtifact: flowRequestArtifact,
            dispatchResult: dispatched,
            evidenceArtifact: evidenceArtifact
        ))
    }

    private func rejectedOutcome(
        error: XcircuiteVerificationDispatcherError,
        status: FlowRunStatus,
        request: XcircuiteCircuitCandidateVerificationRequest,
        boundRuntimeSpec: XcircuiteFlowRuntimeSpec,
        runtimeSpecArtifact: FlowArtifactBinding,
        flowRequest: FlowOperationRequest,
        flowRequestArtifact: FlowArtifactBinding
    ) async throws(XcircuiteCircuitCandidateVerificationError)
        -> XcircuiteCircuitCandidateVerificationOutcome {
        let ledger: FlowRunLedger
        do {
            ledger = try await workspaceStore.loadRunLedger(
                runID: flowRequest.runID
            )
        } catch {
            throw .rejectedRunLoadFailed(String(describing: error))
        }
        guard ledger.runID == flowRequest.runID else {
            throw .rejectedRunMismatch(
                expected: flowRequest.runID,
                actual: ledger.runID
            )
        }
        guard ledger.runManifest.status == status else {
            throw .rejectedRunStatusMismatch(
                expected: status.rawValue,
                actual: ledger.runManifest.status.rawValue
            )
        }
        let record = XcircuiteCircuitCandidateVerificationRejectionRecord(
            runID: flowRequest.runID,
            candidatePlanID: request.candidate.candidatePlan.planID,
            status: status,
            stageResults: ledger.stages,
            dispatcherError: String(describing: error)
        )
        let rejectionArtifact = try await persistProjectJSON(
            record,
            logicalID: "numeric-repair-candidate-verification-rejection",
            fileName: "rejection.json",
            runID: flowRequest.runID,
            role: .output,
            kind: .report
        )
        return .rejected(XcircuiteCircuitCandidateVerificationRejection(
            boundRuntimeSpec: boundRuntimeSpec,
            boundRuntimeSpecArtifact: runtimeSpecArtifact,
            flowRequest: flowRequest,
            flowRequestArtifact: flowRequestArtifact,
            flowStatus: status,
            stageResults: ledger.stages,
            dispatcherError: error,
            rejectionArtifact: rejectionArtifact
        ))
    }

    private func flowRequirements(
        _ request: XcircuiteCircuitCandidateVerificationRequest
    ) throws(XcircuiteCircuitCandidateVerificationError)
        -> [XcircuiteVerificationRequirement] {
        let requirements = request.candidate.mutationExecution.commitExecution
            .verificationRequirements.filter { $0.kind == .flowStage }
        let expected = [Self.simulationStageID, Self.lvsStageID]
        let actual = requirements.compactMap(\.stageID)
        guard actual == expected else {
            throw .verificationContractMismatch(
                expected: expected,
                actual: actual
            )
        }
        return requirements
    }

    private func bindCandidateNetlists(
        simulationNetlist: FlowArtifactBinding,
        lvsSchematicNetlist: FlowArtifactBinding,
        lvsTopCell: String,
        to runtimeSpec: XcircuiteFlowRuntimeSpec,
        requirements: [XcircuiteVerificationRequirement]
    ) throws(XcircuiteCircuitCandidateVerificationError)
        -> XcircuiteFlowRuntimeSpec {
        let requiredStageIDs = Set(requirements.compactMap(\.stageID))
        var counts: [String: Int] = [:]
        var executors: [XcircuiteFlowStageExecutorSpec] = []
        executors.reserveCapacity(runtimeSpec.executors.count)
        for executor in runtimeSpec.executors {
            guard requiredStageIDs.contains(executor.stageID) else {
                executors.append(executor)
                continue
            }
            counts[executor.stageID, default: 0] += 1
            switch executor {
            case .coreSpiceSimulation(var spec)
                where spec.stageID == Self.simulationStageID:
                spec.netlistInput = .artifact(simulationNetlist)
                executors.append(.coreSpiceSimulation(spec))
            case .nativeLVS(var spec) where spec.stageID == Self.lvsStageID:
                guard spec.topCell == lvsTopCell else {
                    throw .lvsTopCellMismatch(
                        expected: lvsTopCell,
                        actual: spec.topCell
                    )
                }
                spec.schematicNetlistPath = nil
                spec.schematicNetlistInput = .artifact(lvsSchematicNetlist)
                executors.append(.nativeLVS(spec))
            default:
                throw XcircuiteCircuitCandidateVerificationError
                    .requiredExecutorKindMismatch(executor.stageID)
            }
        }
        for stageID in requiredStageIDs {
            switch counts[stageID, default: 0] {
            case 0:
                throw .requiredExecutorMissing(stageID)
            case 1:
                break
            default:
                throw .requiredExecutorAmbiguous(stageID)
            }
        }
        return XcircuiteFlowRuntimeSpec(
            schemaVersion: runtimeSpec.schemaVersion,
            toolchainProfile: runtimeSpec.toolchainProfile,
            executors: executors
        )
    }

    private func buildStageInputs(
        request: XcircuiteCircuitCandidateVerificationRequest,
        runtimeSpec: XcircuiteFlowRuntimeSpec,
        requirements: [XcircuiteVerificationRequirement]
    ) async throws(XcircuiteCircuitCandidateVerificationError)
        -> [XcircuiteCandidateVerificationStageInput] {
        var result: [XcircuiteCandidateVerificationStageInput] = []
        result.reserveCapacity(requirements.count)
        for requirement in requirements {
            guard let stageID = requirement.stageID else {
                throw .verificationContractMismatch(
                    expected: [Self.simulationStageID, Self.lvsStageID],
                    actual: requirements.compactMap(\.stageID)
                )
            }
            let executor = runtimeSpec.executors.filter { $0.stageID == stageID }
            guard executor.count == 1, let executor = executor.first else {
                throw executor.isEmpty
                    ? .requiredExecutorMissing(stageID)
                    : .requiredExecutorAmbiguous(stageID)
            }
            let inputs = try await verificationInputs(
                for: executor,
                runtimeSpec: runtimeSpec,
                runID: request.candidate.candidatePlan.runID
            )
            do {
                result.append(
                    try await XcircuiteCandidateVerificationStageInputBuilder(
                        persistence: workspaceStore
                    ).build(
                        commitExecution: request.candidate.mutationExecution
                            .commitExecution,
                        commitExecutionArtifact: request.candidate.mutationArtifacts
                            .commitExecution,
                        requirement: requirement,
                        inputs: inputs,
                        maximumArtifactByteCount: request.maximumArtifactByteCount
                    )
                )
            } catch {
                throw .stageInputBuildFailed(
                    stageID: stageID,
                    reason: String(describing: error)
                )
            }
        }
        return result
    }

    private func verificationInputs(
        for executor: XcircuiteFlowStageExecutorSpec,
        runtimeSpec: XcircuiteFlowRuntimeSpec,
        runID: String
    ) async throws(XcircuiteCircuitCandidateVerificationError)
        -> [XcircuiteCandidateVerificationInput] {
        switch executor {
        case .coreSpiceSimulation(let spec):
            return [try await verificationInput(
                spec.netlistInput,
                stageID: spec.stageID,
                inputID: "simulation-source-netlist",
                kind: .netlist,
                format: .spice,
                runID: runID
            )]
        case .nativeLVS(let spec):
            var inputs: [XcircuiteCandidateVerificationInput] = []
            let schematicInput: XcircuiteFlowInputReference
            do {
                schematicInput = try spec.resolvedSchematicNetlistInput()
            } catch {
                throw .inputResolutionFailed(
                    stageID: spec.stageID,
                    inputID: "lvs-schematic-netlist-input",
                    reason: String(describing: error)
                )
            }
            inputs.append(try await verificationInput(
                schematicInput,
                stageID: spec.stageID,
                inputID: "lvs-schematic-netlist-input",
                kind: .netlist,
                format: .spice,
                runID: runID
            ))
            try await appendOptionalInput(
                spec.resolvedLayoutNetlistInput(),
                to: &inputs,
                stageID: spec.stageID,
                inputID: "lvs-layout-netlist-input",
                kind: .netlist,
                format: .spice,
                runID: runID
            )
            let layoutFormat: ArtifactFormat?
            do {
                layoutFormat = try layoutArtifactFormat(spec.layoutFormat)
            } catch {
                throw .inputResolutionFailed(
                    stageID: spec.stageID,
                    inputID: "lvs-layout-input",
                    reason: String(describing: error)
                )
            }
            try await appendOptionalInput(
                spec.resolvedLayoutGDSInput(),
                to: &inputs,
                stageID: spec.stageID,
                inputID: "lvs-layout-input",
                kind: .layout,
                format: layoutFormat,
                runID: runID
            )
            try await appendOptionalInput(
                spec.resolvedTechnologyInput(
                    toolchainProfile: runtimeSpec.toolchainProfile
                ),
                to: &inputs,
                stageID: spec.stageID,
                inputID: "lvs-technology-input",
                kind: .technology,
                format: .json,
                runID: runID
            )
            try await appendOptionalInput(
                spec.resolvedExtractionProfileInput(
                    toolchainProfile: runtimeSpec.toolchainProfile
                ),
                to: &inputs,
                stageID: spec.stageID,
                inputID: "lvs-extraction-profile-input",
                kind: .technology,
                format: .json,
                runID: runID
            )
            try await appendOptionalInput(
                spec.resolvedExtractionDeckInput(
                    toolchainProfile: runtimeSpec.toolchainProfile
                ),
                to: &inputs,
                stageID: spec.stageID,
                inputID: "lvs-extraction-deck-input",
                kind: .ruleDeck,
                format: nil,
                runID: runID
            )
            try await appendOptionalInput(
                spec.resolvedTerminalEquivalenceInput(),
                to: &inputs,
                stageID: spec.stageID,
                inputID: "lvs-terminal-equivalence-input",
                kind: .constraint,
                format: .json,
                runID: runID
            )
            return inputs
        default:
            throw .requiredExecutorKindMismatch(executor.stageID)
        }
    }

    private func appendOptionalInput(
        _ reference: XcircuiteFlowInputReference?,
        to inputs: inout [XcircuiteCandidateVerificationInput],
        stageID: String,
        inputID: String,
        kind: ArtifactKind,
        format: ArtifactFormat?,
        runID: String
    ) async throws(XcircuiteCircuitCandidateVerificationError) {
        guard let reference else {
            return
        }
        inputs.append(try await verificationInput(
            reference,
            stageID: stageID,
            inputID: inputID,
            kind: kind,
            format: format,
            runID: runID
        ))
    }

    private func verificationInput(
        _ reference: XcircuiteFlowInputReference,
        stageID: String,
        inputID: String,
        kind: ArtifactKind,
        format: ArtifactFormat?,
        runID: String
    ) async throws(XcircuiteCircuitCandidateVerificationError)
        -> XcircuiteCandidateVerificationInput {
        switch reference {
        case .stageArtifact, .stageRawArtifact:
            throw .unsupportedDynamicInput(
                stageID: stageID,
                inputID: inputID
            )
        case .artifact(let binding):
            return .artifact(binding)
        case .path:
            do {
                let runDirectory = try XcircuiteWorkspaceLayout(
                    projectRoot: workspaceStore.projectRoot
                ).runDirectoryURL(for: runID)
                let binding = try await reference.resolveArtifactReference(
                    projectRoot: workspaceStore.projectRoot,
                    runDirectory: runDirectory,
                    infrastructure: workspaceStore,
                    artifactID: inputID,
                    kind: kind,
                    format: format
                )
                return .artifact(binding)
            } catch {
                throw .inputResolutionFailed(
                    stageID: stageID,
                    inputID: inputID,
                    reason: String(describing: error)
                )
            }
        }
    }

    private func layoutArtifactFormat(
        _ format: LVSLayoutFormat?
    ) throws -> ArtifactFormat? {
        switch format {
        case .gds:
            return .gdsii
        case .oasis:
            return .oasis
        case .cif:
            return try ArtifactFormat(rawValue: "cif")
        case .dxf:
            return try ArtifactFormat(rawValue: "dxf")
        case .auto, nil:
            return nil
        }
    }

    private func persistJSON<Value: Encodable & Sendable>(
        _ value: Value,
        logicalID: String,
        fileName: String,
        runID: String,
        kind: ArtifactKind
    ) async throws(XcircuiteCircuitCandidateVerificationError)
        -> FlowArtifactBinding {
        try await persistProjectJSON(
            value,
            logicalID: logicalID,
            fileName: fileName,
            runID: runID,
            role: .input,
            kind: kind
        )
    }

    private func persistProjectJSON<Value: Encodable & Sendable>(
        _ value: Value,
        logicalID: String,
        fileName: String,
        runID: String,
        role: ArtifactRole,
        kind: ArtifactKind
    ) async throws(XcircuiteCircuitCandidateVerificationError)
        -> FlowArtifactBinding {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(value)
            return try await workspaceStore.persistProjectArtifact(
                content: data,
                logicalID: logicalID,
                relativePath: try ArtifactRelativePath(segments: [
                    XcircuiteWorkspaceLayout.directoryName,
                    "candidate-verification-runs",
                    runID,
                    fileName,
                ]),
                descriptor: ArtifactDescriptor(
                    role: role,
                    kind: kind,
                    format: .json
                ),
                producer: nil,
                mode: .immutable
            )
        } catch {
            throw .artifactPersistenceFailed(String(describing: error))
        }
    }
}
