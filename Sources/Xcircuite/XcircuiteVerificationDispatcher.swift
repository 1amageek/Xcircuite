import CircuiteFoundation
import DesignFlowKernel
import Foundation

public struct XcircuiteVerificationDispatcher: Sendable {
    private let runner: any XcircuiteFlowRunning
    private let artifactReader: any XcircuiteArtifactBindingReading
    private let extractorRegistry: XcircuiteCandidateStageEvidenceExtractorRegistry

    public init(
        runner: any XcircuiteFlowRunning,
        artifactReader: any XcircuiteArtifactBindingReading,
        extractorRegistry: XcircuiteCandidateStageEvidenceExtractorRegistry
    ) {
        self.runner = runner
        self.artifactReader = artifactReader
        self.extractorRegistry = extractorRegistry
    }

    public init(
        runner: any XcircuiteFlowRunning,
        artifactReader: any XcircuiteArtifactBindingReading
    ) throws {
        try self.init(
            runner: runner,
            artifactReader: artifactReader,
            extractorRegistry: runner.operationRegistry
                .makeCandidateStageEvidenceExtractorRegistry()
        )
    }

    public func dispatch(
        _ request: XcircuiteVerificationDispatchRequest
    ) async throws(XcircuiteVerificationDispatcherError)
        -> XcircuiteVerificationDispatchResult {
        guard request.maximumArtifactByteCount > 0 else {
            throw .zeroArtifactBudget
        }
        let persistedExecution = try await loadPersistedCommitExecution(request)
        guard persistedExecution == request.commitExecution else {
            throw .persistedCommitExecutionMismatch
        }
        guard request.commitExecution.runID == request.flowRequest.runID else {
            throw .runIDMismatch(
                expected: request.commitExecution.runID,
                actual: request.flowRequest.runID
            )
        }
        guard case .committed(let receipt) = request.commitExecution.commitResult else {
            throw .candidateNotCommitted
        }

        let requirements = try flowRequirements(
            request.commitExecution.verificationRequirements
        )
        let requiredStageIDs = Set(requirements.keys)
        try validateFlowStageDefinitions(
            request.flowRequest.stages,
            requiredStageIDs: requiredStageIDs
        )
        try validateStageRegistrations(requirements)
        let inputs = try await validateStageInputs(
            request.stageInputs,
            requirements: requirements,
            runID: request.commitExecution.runID,
            candidateRevision: receipt.candidateRevision,
            semanticGraphDigest: request.commitExecution.editScope.semanticGraphDigest,
            commitReceipt: request.commitExecutionArtifact.reference,
            maximumArtifactByteCount: request.maximumArtifactByteCount,
            flowStageInputs: request.flowRequest.stageInputs,
            flowStages: request.flowRequest.stages
        )

        let flowResult: FlowRunResult
        do {
            flowResult = try await runner.run(request: request.flowRequest)
        } catch {
            throw .flowRuntimeFailed(String(describing: error))
        }
        guard flowResult.runID == request.flowRequest.runID else {
            throw .flowRunIDMismatch(
                expected: request.flowRequest.runID,
                actual: flowResult.runID
            )
        }
        guard flowResult.status == .succeeded else {
            throw .flowRunDidNotSucceed(flowResult.status)
        }
        let resultsByStageID = try stageResultsByID(flowResult.stages)

        var evidence: [FlowCandidateStageEvidence] = []
        evidence.reserveCapacity(requirements.count)
        for stageID in requirements.keys.sorted() {
            guard let stageResult = resultsByStageID[stageID] else {
                throw .requiredStageResultMissing(stageID)
            }
            guard stageResult.status == .succeeded else {
                throw .requiredStageDidNotSucceed(
                    stageID: stageID,
                    status: stageResult.status
                )
            }
            guard let extractor = extractorRegistry.extractor(for: stageID) else {
                throw .evidenceExtractorUnavailable(stageID)
            }
            guard let stageInput = inputs[stageID] else {
                throw .stageInputUnavailable(stageID)
            }
            let expectedInputArtifacts: [ArtifactReference]
            do {
                expectedInputArtifacts = try await
                    XcircuiteCandidateVerificationInputResolver()
                    .resolveAfterRun(
                        declarations: stageInput.context.inputDeclarations,
                        availableArtifacts: stageInput.artifacts,
                        stageResults: resultsByStageID,
                        reader: artifactReader,
                        maximumArtifactByteCount: request.maximumArtifactByteCount
                    )
                    .map(\.reference)
            } catch let error {
                throw .stageInputResolutionFailed(
                    stageID: stageID,
                    error: error
                )
            }
            do {
                evidence.append(
                    try await extractor.extractEvidence(
                        from: stageResult,
                        runID: request.commitExecution.runID,
                        candidateRevision: receipt.candidateRevision,
                        semanticGraphDigest: request.commitExecution.editScope
                            .semanticGraphDigest,
                        commitReceipt: request.commitExecutionArtifact.reference,
                        expectedInputArtifacts: expectedInputArtifacts,
                        reading: artifactReader,
                        maximumArtifactByteCount: request.maximumArtifactByteCount
                    )
                )
            } catch let error {
                throw .evidenceExtractionFailed(
                    stageID: stageID,
                    error: error
                )
            }
        }

        let binding: FlowCandidateEvidenceBinding
        do {
            binding = try FlowCandidateEvidenceBinding.contentAddressed(
                runID: request.commitExecution.runID,
                baseRevision: request.commitExecution.editScope.baseRevision,
                candidateRevision: receipt.candidateRevision,
                semanticGraphDigest: request.commitExecution.editScope
                    .semanticGraphDigest,
                resolutionEvidenceDigest: request.commitExecution.editScope
                    .resolutionEvidenceDigest,
                mutationPlanDigest: request.commitExecution.mutationPlanDigest,
                commitReceipt: request.commitExecutionArtifact.reference,
                stageEvidence: evidence
            )
            try FlowCandidateEvidenceBindingValidator().validate(
                binding,
                requiredStageIDs: requiredStageIDs
            )
        } catch {
            throw .evidenceBindingFailed(String(describing: error))
        }
        return XcircuiteVerificationDispatchResult(
            flowResult: flowResult,
            evidenceBinding: binding
        )
    }

    private func loadPersistedCommitExecution(
        _ request: XcircuiteVerificationDispatchRequest
    ) async throws(XcircuiteVerificationDispatcherError)
        -> XcircuiteCandidateCommitExecution {
        let data: Data
        do {
            data = try await XcircuiteArtifactBindingVerifier(
                reader: artifactReader
            ).loadVerifiedContent(
                for: request.commitExecutionArtifact,
                maximumArtifactByteCount: request.maximumArtifactByteCount
            )
        } catch let error {
            throw .commitArtifactVerificationFailed(error)
        }
        do {
            return try JSONDecoder().decode(
                XcircuiteCandidateCommitExecution.self,
                from: data
            )
        } catch {
            throw .commitArtifactDecodeFailed(String(describing: error))
        }
    }

    private func flowRequirements(
        _ requirements: [XcircuiteVerificationRequirement]
    ) throws(XcircuiteVerificationDispatcherError)
        -> [String: XcircuiteVerificationRequirement] {
        var byStageID: [String: XcircuiteVerificationRequirement] = [:]
        for requirement in requirements where requirement.kind == .flowStage {
            guard let stageID = requirement.stageID, !stageID.isEmpty else {
                throw .requirementMissingStageID(requirement.requirementID)
            }
            guard let canonicalResultLogicalID = requirement.canonicalResultLogicalID,
                  !canonicalResultLogicalID.isEmpty else {
                throw .requirementMissingCanonicalResultLogicalID(
                    requirement.requirementID
                )
            }
            guard let attestationLogicalID = requirement.attestationLogicalID,
                  !attestationLogicalID.isEmpty else {
                throw .requirementMissingAttestationLogicalID(
                    requirement.requirementID
                )
            }
            guard byStageID.updateValue(requirement, forKey: stageID) == nil else {
                throw .duplicateStageRequirement(stageID)
            }
        }
        return byStageID
    }

    private func validateFlowStageDefinitions(
        _ definitions: [FlowStageDefinition],
        requiredStageIDs: Set<String>
    ) throws(XcircuiteVerificationDispatcherError) {
        var declaredStageIDs = Set<String>()
        for definition in definitions
            where !declaredStageIDs.insert(definition.stageID).inserted {
            throw .duplicateFlowStageDefinition(definition.stageID)
        }
        for stageID in requiredStageIDs where !declaredStageIDs.contains(stageID) {
            throw .requiredStageNotDeclared(stageID)
        }
    }

    private func validateStageRegistrations(
        _ requirements: [String: XcircuiteVerificationRequirement]
    ) throws(XcircuiteVerificationDispatcherError) {
        for (stageID, requirement) in requirements {
            let registrations = runner.operationRegistry.stageRegistrations.filter {
                $0.spec.stageID == stageID
            }
            guard !registrations.isEmpty else {
                throw .requiredStageNotRegistered(stageID)
            }
            guard registrations.count == 1 else {
                throw .ambiguousStageRegistration(stageID)
            }
            guard let extractor = extractorRegistry.extractor(for: stageID) else {
                throw .evidenceExtractorUnavailable(stageID)
            }
            guard extractor.evidenceType == requirement.requiredEvidenceType else {
                throw .requiredEvidenceTypeMismatch(
                    stageID: stageID,
                    expected: requirement.requiredEvidenceType,
                    actual: extractor.evidenceType
                )
            }
            guard extractor.canonicalResultLogicalID
                    == requirement.canonicalResultLogicalID else {
                throw .canonicalResultLogicalIDMismatch(
                    stageID: stageID,
                    expected: requirement.canonicalResultLogicalID ?? "",
                    actual: extractor.canonicalResultLogicalID
                )
            }
            guard extractor.attestationLogicalID == requirement.attestationLogicalID else {
                throw .attestationLogicalIDMismatch(
                    stageID: stageID,
                    expected: requirement.attestationLogicalID ?? "",
                    actual: extractor.attestationLogicalID
                )
            }
        }
    }

    private func validateStageInputs(
        _ stageInputs: [XcircuiteCandidateVerificationStageInput],
        requirements: [String: XcircuiteVerificationRequirement],
        runID: String,
        candidateRevision: DesignRevisionReference,
        semanticGraphDigest: ContentDigest,
        commitReceipt: ArtifactReference,
        maximumArtifactByteCount: UInt64,
        flowStageInputs: [FlowStageInputBinding],
        flowStages: [FlowStageDefinition]
    ) async throws(XcircuiteVerificationDispatcherError)
        -> [String: XcircuiteCandidateVerificationStageInput] {
        let requiredStageIDs = Set(requirements.keys)
        var inputsByStageID: [String: XcircuiteCandidateVerificationStageInput] = [:]
        for input in stageInputs {
            guard requiredStageIDs.contains(input.stageID) else {
                throw .unexpectedStageInput(input.stageID)
            }
            guard inputsByStageID.updateValue(input, forKey: input.stageID) == nil else {
                throw .duplicateStageInput(input.stageID)
            }
            let persistedContext: XcircuiteCandidateVerificationContext
            do {
                persistedContext = try await XcircuiteCandidateVerificationContextArtifactLoader(
                    reader: artifactReader
                ).load(input.contextArtifact)
            } catch let error {
                throw .stageContextArtifactInvalid(
                    stageID: input.stageID,
                    error: error
                )
            }
            guard persistedContext == input.context else {
                throw .stageContextValueMismatch(input.stageID)
            }
            guard input.context.runID == runID else {
                throw .stageContextRunIDMismatch(
                    stageID: input.stageID,
                    expected: runID,
                    actual: input.context.runID
                )
            }
            guard input.context.stageID == input.stageID else {
                throw .stageContextValueMismatch(input.stageID)
            }
            guard input.context.candidateRevision == candidateRevision else {
                throw .stageInputCandidateMismatch(
                    stageID: input.stageID,
                    expected: candidateRevision,
                    actual: input.context.candidateRevision
                )
            }
            guard input.context.semanticGraphDigest == semanticGraphDigest else {
                throw .stageInputGraphMismatch(
                    stageID: input.stageID,
                    expected: semanticGraphDigest,
                    actual: input.context.semanticGraphDigest
                )
            }
            guard input.context.commitReceipt == commitReceipt else {
                throw .stageContextReceiptMismatch(input.stageID)
            }
            guard let requirement = requirements[input.stageID] else {
                throw .unexpectedStageInput(input.stageID)
            }
            guard input.context.evidenceType == requirement.requiredEvidenceType else {
                throw .stageContextEvidenceTypeMismatch(input.stageID)
            }
            guard input.context.canonicalResultLogicalID
                    == requirement.canonicalResultLogicalID,
                  input.context.attestationLogicalID
                    == requirement.attestationLogicalID else {
                throw .stageContextOutputContractMismatch(input.stageID)
            }
            guard input.context.maximumArtifactByteCount == maximumArtifactByteCount else {
                throw .stageContextBudgetMismatch(
                    stageID: input.stageID,
                    expected: maximumArtifactByteCount,
                    actual: input.context.maximumArtifactByteCount
                )
            }
            var artifactIDs = Set<ArtifactID>()
            var logicalIDs = Set<String>()
            for artifact in input.artifacts {
                guard artifactIDs.insert(artifact.reference.id).inserted else {
                    throw .duplicateStageInputArtifact(
                        stageID: input.stageID,
                        artifactID: artifact.reference.id
                    )
                }
                guard logicalIDs.insert(artifact.logicalID).inserted else {
                    throw .duplicateStageInputLogicalID(
                        stageID: input.stageID,
                        logicalID: artifact.logicalID
                    )
                }
            }
            guard input.inputs.map(\.declaration)
                    == input.context.inputDeclarations else {
                throw .stageContextValueMismatch(input.stageID)
            }
        }
        for stageID in requiredStageIDs where inputsByStageID[stageID] == nil {
            throw .stageInputUnavailable(stageID)
        }
        var flowInputsByStageID: [String: FlowStageInputBinding] = [:]
        for input in flowStageInputs {
            guard flowInputsByStageID.updateValue(input, forKey: input.stageID) == nil else {
                throw .flowStageInputMismatch(input.stageID)
            }
        }
        for (stageID, input) in inputsByStageID {
            let expected = input.flowStageInputBinding
            guard flowInputsByStageID[stageID] == expected else {
                throw .flowStageInputMismatch(stageID)
            }
        }
        try validateDynamicInputOrdering(
            inputsByStageID,
            flowStages: flowStages
        )
        return inputsByStageID
    }

    private func validateDynamicInputOrdering(
        _ inputsByStageID: [String: XcircuiteCandidateVerificationStageInput],
        flowStages: [FlowStageDefinition]
    ) throws(XcircuiteVerificationDispatcherError) {
        do {
            try XcircuiteCandidateVerificationInputOrderValidator().validate(
                declarationsByStageID: inputsByStageID.mapValues {
                    $0.context.inputDeclarations
                },
                orderedStageIDs: flowStages.map(\.stageID)
            )
        } catch let error {
            throw .stageInputOrderingInvalid(error)
        }
    }

    private func stageResultsByID(
        _ results: [FlowStageResult]
    ) throws(XcircuiteVerificationDispatcherError) -> [String: FlowStageResult] {
        var byStageID: [String: FlowStageResult] = [:]
        for result in results
            where byStageID.updateValue(result, forKey: result.stageID) != nil {
            throw .duplicateStageResult(result.stageID)
        }
        return byStageID
    }
}
