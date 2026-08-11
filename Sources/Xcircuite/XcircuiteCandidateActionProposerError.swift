public enum XcircuiteCandidateActionProposerError: Error, Sendable, Hashable {
    case operationBindingMismatch(
        expected: XcircuiteOperationKey,
        actual: XcircuiteOperationKey
    )
    case unknownObjective(actionID: String, objectiveID: String)
    case duplicateActionID(String)
}
