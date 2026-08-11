import DesignFlowKernel

/// Converts one executable planning action into one exact database candidate.
///
/// The operation registry remains the source of handler identity, input schema,
/// and verification requirements. The planning translator cannot introduce an
/// executable operation through this boundary.
public struct XcircuiteRegisteredCandidatePlanBuilder:
    XcircuiteCandidatePlanBuilding,
    Sendable
{
    private let operationRegistry: XcircuiteOperationRegistry

    public init(operationRegistry: XcircuiteOperationRegistry) {
        self.operationRegistry = operationRegistry
    }

    public func build(
        _ request: XcircuiteRegisteredCandidatePlanBuildRequest
    ) throws -> XcircuiteCandidatePlan {
        for (field, value) in [
            ("planID", request.planID),
            ("problemID", request.planningProblem.problemID),
            ("runID", request.planningProblem.runID),
            ("selectedActionID", request.selectedActionID),
        ] where value.isEmpty {
            throw XcircuiteRegisteredCandidatePlanBuilderError
                .emptyIdentity(field: field)
        }

        let action = try selectedAction(
            request.selectedActionID,
            in: request.planningProblem
        )
        let operationKey = XcircuiteOperationKey(
            domainID: action.domainID,
            operationID: action.operationID
        )
        guard operationRegistry.isCandidateMutationExecutable(operationKey) else {
            throw XcircuiteRegisteredCandidatePlanBuilderError
                .operationNotExecutable(operationKey)
        }
        let executable = try executableRegistration(for: operationKey)
        guard Set(action.verificationGates)
            == Set(executable.requiredVerification.map(\.requirementID)) else {
            throw XcircuiteRegisteredCandidatePlanBuilderError
                .actionVerificationContractMismatch(action.actionID)
        }

        let references = try planningReferences(
            in: request.planningProblem
        )
        let mutationArtifactID = request.mutationInputArtifact.reference.id
            .description
        guard let mutationReference = references.first(where: {
            $0.artifactID == mutationArtifactID
        }) else {
            throw XcircuiteRegisteredCandidatePlanBuilderError
                .mutationInputReferenceMissing(artifactID: mutationArtifactID)
        }
        guard action.requiredInputRefs.contains(mutationReference.refID) else {
            throw XcircuiteRegisteredCandidatePlanBuilderError
                .mutationInputReferenceNotRequired(
                    referenceID: mutationReference.refID
                )
        }
        guard mutationReference.kind == executable.inputSchemaID else {
            throw XcircuiteRegisteredCandidatePlanBuilderError
                .mutationInputSchemaMismatch(
                    expected: executable.inputSchemaID,
                    actual: mutationReference.kind
                )
        }

        let problemReference = XcircuitePlanningReference(
            refID: "planning-problem",
            kind: "planning-problem",
            artifactID: request.planningProblemArtifact.reference.id.description
        )
        let plan = XcircuiteCandidatePlan(
            planID: request.planID,
            problemID: request.planningProblem.problemID,
            runID: request.planningProblem.runID,
            sourceProblemRef: problemReference,
            sourceReferences: [problemReference] + references,
            mutationInputArtifact: request.mutationInputArtifact,
            editScope: request.editScope,
            operationKey: operationKey,
            handlerVersion: executable.registration.handlerVersion,
            inputSchemaID: executable.inputSchemaID,
            parameterHints: action.parameterHints,
            verificationRequirements: executable.requiredVerification
        )
        do {
            try XcircuiteCandidatePlanValidator(
                operationRegistry: operationRegistry
            ).validate(plan)
        } catch let error {
            throw XcircuiteRegisteredCandidatePlanBuilderError
                .candidatePlanInvalid(error)
        }
        return plan
    }

    private func executableRegistration(
        for operationKey: XcircuiteOperationKey
    ) throws -> (
        registration: XcircuiteOperationRegistration,
        inputSchemaID: String,
        requiredVerification: [XcircuiteVerificationRequirement]
    ) {
        guard let registration = operationRegistry.registration(
            for: operationKey
        ) else {
            throw XcircuiteRegisteredCandidatePlanBuilderError
                .candidateMutationRegistrationUnavailable(operationKey)
        }
        switch registration.kind {
        case .mutation:
            guard let mutation = operationRegistry.mutationRegistration(
                for: operationKey
            ) else {
                throw XcircuiteRegisteredCandidatePlanBuilderError
                    .candidateMutationRegistrationUnavailable(operationKey)
            }
            return (
                registration: mutation.registration,
                inputSchemaID: mutation.inputSchemaID,
                requiredVerification: mutation.requiredVerification
            )
        case .stageThenImport:
            guard let stageThenImport = operationRegistry
                .stageThenImportRegistration(for: operationKey) else {
                throw XcircuiteRegisteredCandidatePlanBuilderError
                    .candidateMutationRegistrationUnavailable(operationKey)
            }
            return (
                registration: stageThenImport.registration,
                inputSchemaID: stageThenImport.inputSchemaID,
                requiredVerification: stageThenImport.requiredVerification
            )
        case .stage, .policy:
            throw XcircuiteRegisteredCandidatePlanBuilderError
                .operationNotExecutable(operationKey)
        }
    }

    private func selectedAction(
        _ actionID: String,
        in problem: XcircuiteCircuitPlanningProblem
    ) throws -> XcircuitePlanningCandidateAction {
        let matches = problem.candidateActions.filter {
            $0.actionID == actionID
        }
        guard matches.count <= 1 else {
            throw XcircuiteRegisteredCandidatePlanBuilderError
                .duplicateActionID(actionID)
        }
        guard let action = matches.first else {
            throw XcircuiteRegisteredCandidatePlanBuilderError
                .actionNotFound(actionID)
        }
        return action
    }

    private func planningReferences(
        in problem: XcircuiteCircuitPlanningProblem
    ) throws -> [XcircuitePlanningReference] {
        var referencesByID: [String: XcircuitePlanningReference] = [:]
        var ordered: [XcircuitePlanningReference] = []
        for reference in problem.sourceRefs + problem.initialStateRefs {
            if let existing = referencesByID[reference.refID] {
                guard existing == reference else {
                    throw XcircuiteRegisteredCandidatePlanBuilderError
                        .conflictingPlanningReference(reference.refID)
                }
                continue
            }
            guard reference.refID != "planning-problem" else {
                throw XcircuiteRegisteredCandidatePlanBuilderError
                    .duplicatePlanningReference(reference.refID)
            }
            referencesByID[reference.refID] = reference
            ordered.append(reference)
        }
        return ordered.sorted { $0.refID < $1.refID }
    }
}
