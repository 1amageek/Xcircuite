public struct XcircuitePlanningProblemDraft: Sendable, Hashable {
    package let problem: XcircuiteCircuitPlanningProblem

    public init(problem: XcircuiteCircuitPlanningProblem) {
        var draft = problem
        draft.actionDomainRefs = []
        draft.candidateActions = []
        self.problem = draft
    }

    public var problemID: String { problem.problemID }
    public var runID: String { problem.runID }
    public var objectives: [XcircuitePlanningObjective] { problem.objectives }
    public var constraints: [XcircuitePlanningConstraint] { problem.constraints }
    public var sourceReferences: [XcircuitePlanningReference] { problem.sourceRefs }
    public var initialStateReferences: [XcircuitePlanningReference] { problem.initialStateRefs }

    package func materialize(
        actionDomainRefs: [String],
        candidateActions: [XcircuitePlanningCandidateAction]
    ) -> XcircuiteCircuitPlanningProblem {
        var result = problem
        result.actionDomainRefs = actionDomainRefs
        result.candidateActions = candidateActions
        return result
    }
}
