public protocol XcircuitePlanningProblemTranslating: Sendable {
    var source: XcircuitePlanningProblemSource { get }

    func translate(
        _ context: XcircuitePlanningTranslationContext
    ) async throws -> XcircuitePlanningProblemDraft
}
