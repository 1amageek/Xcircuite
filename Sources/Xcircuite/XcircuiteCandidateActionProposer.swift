public struct XcircuiteCandidateActionProposer: Sendable {
    private let operationRegistry: XcircuiteOperationRegistry

    public init(operationRegistry: XcircuiteOperationRegistry) {
        self.operationRegistry = operationRegistry
    }

    public func attachExecutableActions(
        to draft: XcircuitePlanningProblemDraft
    ) async throws -> XcircuiteCircuitPlanningProblem {
        var actions: [XcircuitePlanningCandidateAction] = []
        for registration in operationRegistry.mutationRegistrations
            where operationRegistry.isCandidateMutationExecutable(
                registration.registration.key
            ) {
            let proposed = try await registration.proposer.proposeCandidateActions(
                for: draft,
                operation: registration.registration
            )
            try validateBinding(proposed, registration: registration.registration)
            actions.append(contentsOf: proposed)
        }
        for registration in operationRegistry.stageThenImportRegistrations
            where operationRegistry.isCandidateMutationExecutable(
                registration.registration.key
            ) {
            let proposed = try await registration.proposer.proposeCandidateActions(
                for: draft,
                operation: registration.registration
            )
            try validateBinding(proposed, registration: registration.registration)
            actions.append(contentsOf: proposed)
        }
        let objectiveIDs = Set(draft.objectives.map(\.objectiveID))
        var actionIDs: Set<String> = []
        for action in actions {
            let actualKey = XcircuiteOperationKey(
                domainID: action.domainID,
                operationID: action.operationID
            )
            guard operationRegistry.isCandidateMutationExecutable(actualKey) else {
                throw XcircuiteCandidateActionProposerError.operationBindingMismatch(
                    expected: actualKey,
                    actual: actualKey
                )
            }
            for objectiveID in action.sourceObjectiveIDs
                where !objectiveIDs.contains(objectiveID)
            {
                throw XcircuiteCandidateActionProposerError.unknownObjective(
                    actionID: action.actionID,
                    objectiveID: objectiveID
                )
            }
            guard actionIDs.insert(action.actionID).inserted else {
                throw XcircuiteCandidateActionProposerError.duplicateActionID(
                    action.actionID
                )
            }
        }

        let projectedActions = actions.map { action in
            var projected = action
            projected.maturity = operationRegistry.projectedMaturity(
                for: XcircuiteOperationKey(
                    domainID: action.domainID,
                    operationID: action.operationID
                )
            )
            return projected
        }
        let orderedActions = projectedActions.sorted {
            if $0.domainID != $1.domainID { return $0.domainID < $1.domainID }
            if $0.operationID != $1.operationID { return $0.operationID < $1.operationID }
            return $0.actionID < $1.actionID
        }
        return draft.materialize(
            actionDomainRefs: Array(Set(orderedActions.map(\.domainID))).sorted(),
            candidateActions: orderedActions
        )
    }

    private func validateBinding(
        _ actions: [XcircuitePlanningCandidateAction],
        registration: XcircuiteOperationRegistration
    ) throws {
        for action in actions {
            let actual = XcircuiteOperationKey(
                domainID: action.domainID,
                operationID: action.operationID
            )
            guard actual == registration.key else {
                throw XcircuiteCandidateActionProposerError.operationBindingMismatch(
                    expected: registration.key,
                    actual: actual
                )
            }
        }
    }
}
