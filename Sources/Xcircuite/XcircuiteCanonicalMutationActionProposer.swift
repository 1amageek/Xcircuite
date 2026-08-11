public struct XcircuiteCanonicalMutationActionProposer:
    XcircuiteCandidateActionProposalMaking,
    Sendable
{
    private let operationKey: XcircuiteOperationKey
    private let inputSchemaID: String
    private let verificationGateIDs: [String]

    public init(
        operationKey: XcircuiteOperationKey,
        inputSchemaID: String,
        verificationGateIDs: [String]
    ) {
        self.operationKey = operationKey
        self.inputSchemaID = inputSchemaID
        self.verificationGateIDs = verificationGateIDs.sorted()
    }

    public func proposeCandidateActions(
        for draft: XcircuitePlanningProblemDraft,
        operation: XcircuiteOperationRegistration
    ) async throws -> [XcircuitePlanningCandidateAction] {
        guard operation.key == operationKey else {
            throw XcircuiteCanonicalMutationActionProposerError.operationMismatch(
                expected: operationKey,
                actual: operation.key
            )
        }
        let references = (draft.sourceReferences + draft.initialStateReferences)
            .filter {
                $0.kind == inputSchemaID
                    && $0.artifactID?.isEmpty == false
            }
            .sorted { $0.refID < $1.refID }

        return references.enumerated().compactMap { index, reference in
            let objectiveIDs = draft.objectives
                .filter { $0.sourceRefIDs.contains(reference.refID) }
                .map(\.objectiveID)
                .sorted()
            guard !objectiveIDs.isEmpty else { return nil }
            return XcircuitePlanningCandidateAction(
                actionID: "canonical-replacement-\(operationKey.operationID)-\(index)",
                domainID: operationKey.domainID,
                operationID: operationKey.operationID,
                maturity: .planned,
                reason: "Replace one canonical facet from the exact typed source artifact.",
                sourceObjectiveIDs: objectiveIDs,
                requiredInputRefs: [reference.refID],
                verificationGates: verificationGateIDs,
                parameterHints: [
                    "mutationInputReferenceID": .text(reference.refID),
                ]
            )
        }
    }
}
